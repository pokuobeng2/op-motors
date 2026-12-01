-- Migration: Keep sold vehicles publicly visible for a configurable number of months (default: 1)

-- 1. Track when a vehicle was marked as sold
alter table public.vehicles
  add column if not exists sold_at timestamptz;

update public.vehicles
  set sold_at = coalesce(updated_at, now())
  where status = 'sold' and sold_at is null;

create index if not exists vehicles_sold_at_idx
  on public.vehicles (sold_at desc)
  where status = 'sold';

-- 2. Configurable sold visibility window (in months) in site_settings (default: 1 month)
alter table public.site_settings
  add column if not exists sold_visibility_months integer not null default 1
  check (sold_visibility_months >= 0);

-- 3. Public visibility helper used by RLS policies
create or replace function public.is_vehicle_publicly_visible(
  _status public.vehicle_status,
  _sold_at timestamptz
)
returns boolean
language sql
stable
security invoker
set search_path = public
as $$
  select _status in ('available', 'reserved')
    or (
      _status = 'sold'
      and _sold_at is not null
      and exists (
        select 1
        from public.site_settings s
        where s.id = 1
          and s.sold_visibility_months > 0
          and _sold_at + make_interval(months => s.sold_visibility_months) > now()
      )
    )
$$;

grant execute on function public.is_vehicle_publicly_visible(public.vehicle_status, timestamptz) to anon, authenticated;

-- 4. Update public RLS policies on vehicles & vehicle_images
drop policy if exists "Public views listed vehicles" on public.vehicles;
create policy "Public views listed vehicles" on public.vehicles
  for select to anon, authenticated
  using (public.is_vehicle_publicly_visible(status, sold_at));

drop policy if exists "Public views images of listed vehicles" on public.vehicle_images;
create policy "Public views images of listed vehicles" on public.vehicle_images
  for select to anon, authenticated
  using (
    exists (
      select 1
      from public.vehicles v
      where v.id = vehicle_id
        and public.is_vehicle_publicly_visible(v.status, v.sold_at)
    )
  );

-- 5. Update vehicle triggers to manage sold_at automatically and preserve mark_sold-only permissions
create or replace function public.vehicle_before_write()
returns trigger language plpgsql security definer set search_path = public as $$
declare _uid uuid := auth.uid();
begin
  if tg_op = 'INSERT' then
    if new.slug is null or new.slug = '' then
      new.slug := trim(both '-' from lower(regexp_replace(new.year::text || '-' || new.make || '-' || new.model || '-' || new.reference, '[^a-zA-Z0-9]+', '-', 'g')));
    end if;
    new.created_by := coalesce(new.created_by, _uid);
    new.updated_by := _uid;
    if new.status = 'available' then
      raise exception 'Add a main photograph before publishing this vehicle';
    end if;
    if new.status <> 'available' then new.is_featured := false; end if;
    if new.status = 'sold' then
      new.sold_at := coalesce(new.sold_at, now());
    else
      new.sold_at := null;
    end if;
    return new;
  end if;

  -- UPDATE
  new.slug := old.slug;
  new.reference := old.reference;
  if _uid is not null then
    if new.price is distinct from old.price and not public.has_permission(_uid, 'update_prices') then
      raise exception 'You do not have permission to change vehicle prices';
    end if;
    if new.is_featured is distinct from old.is_featured and not public.has_permission(_uid, 'manage_featured') then
      raise exception 'You do not have permission to manage featured vehicles';
    end if;
    if new.status is distinct from old.status then
      if new.status = 'sold' and not public.has_permission(_uid, 'mark_sold') then
        raise exception 'You do not have permission to mark vehicles as sold';
      elsif new.status <> 'sold' and not (public.has_permission(_uid, 'edit_vehicles') or public.has_permission(_uid, 'mark_sold')) then
        raise exception 'You do not have permission to change vehicle status';
      end if;
    end if;
    if (to_jsonb(new) - array['price','status','is_featured','updated_at','updated_by','published_at','sold_at'])
       is distinct from (to_jsonb(old) - array['price','status','is_featured','updated_at','updated_by','published_at','sold_at'])
       and not (public.has_permission(_uid, 'edit_vehicles') or (old.created_by = _uid and public.has_permission(_uid, 'add_vehicles'))) then
      raise exception 'You do not have permission to edit vehicle details';
    end if;
  end if;

  if new.status = 'available' and old.status is distinct from 'available' then
    if not exists (select 1 from public.vehicle_images where vehicle_id = new.id) then
      raise exception 'Add a main photograph before publishing this vehicle';
    end if;
    new.published_at := coalesce(new.published_at, now());
  end if;

  if new.status = 'sold' and old.status is distinct from 'sold' then
    new.sold_at := now();
  elsif new.status <> 'sold' then
    new.sold_at := null;
  else
    new.sold_at := old.sold_at;
  end if;

  if new.status <> 'available' then new.is_featured := false; end if;
  new.updated_at := now();
  new.updated_by := _uid;
  return new;
end $$;

create or replace function public.vehicle_after_write()
returns trigger language plpgsql security definer set search_path = public as $$
declare _label text;
begin
  if tg_op = 'DELETE' then
    _label := old.year || ' ' || old.make || ' ' || old.model || ' (' || old.reference || ')';
    perform public.log_activity('vehicle_deleted', 'vehicle', old.id, 'Deleted ' || _label);
    return old;
  end if;
  _label := new.year || ' ' || new.make || ' ' || new.model || ' (' || new.reference || ')';
  if tg_op = 'INSERT' then
    perform public.log_activity('vehicle_created', 'vehicle', new.id, 'Added ' || _label);
    return new;
  end if;
  if new.price is distinct from old.price then
    perform public.log_activity('price_changed', 'vehicle', new.id, 'Changed price of ' || _label,
      jsonb_build_object('from', old.price, 'to', new.price));
  end if;
  if new.status is distinct from old.status then
    if new.status = 'available' and old.status = 'draft' then
      perform public.log_activity('vehicle_published', 'vehicle', new.id, 'Published ' || _label);
    else
      perform public.log_activity('status_changed', 'vehicle', new.id, 'Changed status of ' || _label || ' to ' || new.status,
        jsonb_build_object('from', old.status, 'to', new.status));
    end if;
  end if;
  if new.is_featured is distinct from old.is_featured then
    perform public.log_activity('featured_changed', 'vehicle', new.id,
      (case when new.is_featured then 'Featured ' else 'Removed from featured: ' end) || _label);
  end if;
  if (to_jsonb(new) - array['price','status','is_featured','updated_at','updated_by','published_at','sold_at'])
     is distinct from (to_jsonb(old) - array['price','status','is_featured','updated_at','updated_by','published_at','sold_at']) then
    perform public.log_activity('vehicle_updated', 'vehicle', new.id, 'Edited ' || _label);
  end if;
  return new;
end $$;
