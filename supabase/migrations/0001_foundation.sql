-- Klicks OS — foundation: users, roles, permissions, clients.
-- Security lives here, in row-level security (RLS), not only in the app's screens.

create extension if not exists "pgcrypto";

-- ───────────── Types ─────────────
create type public.role_kind as enum ('owner', 'staff', 'client');
create type public.access_level as enum ('none', 'view', 'edit');
create type public.client_scope as enum ('all', 'assigned');
create type public.client_type as enum ('retainer', 'one_time');
create type public.client_status as enum ('onboarding', 'active', 'paused', 'ended');

-- Modules the permission screen controls.
create type public.app_module as enum (
  'crm', 'clients', 'deliverables', 'tasks', 'production', 'calendar',
  'creators', 'requests', 'finance', 'dashboard', 'sops', 'time', 'settings'
);

-- ───────────── Roles and permissions ─────────────
create table public.roles (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  kind public.role_kind not null default 'staff',
  is_system boolean not null default false,
  created_at timestamptz not null default now()
);

create table public.role_permissions (
  role_id uuid not null references public.roles(id) on delete cascade,
  module public.app_module not null,
  access public.access_level not null default 'none',
  primary key (role_id, module)
);

-- Fields hidden from a role even inside modules it can see (package_price, billing_amount, deal_value, creator_fee).
create table public.role_hidden_fields (
  role_id uuid not null references public.roles(id) on delete cascade,
  field text not null,
  primary key (role_id, field)
);

-- ───────────── People ─────────────
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  full_name text,
  role_id uuid references public.roles(id),
  client_scope public.client_scope not null default 'assigned',
  client_id uuid, -- set only for client logins; FK added below
  expected_daily_hours numeric(4,2) not null default 7,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

-- ───────────── Clients ─────────────
create table public.clients (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  instagram text,
  website text,
  type public.client_type not null default 'retainer',
  status public.client_status not null default 'onboarding',
  billing_day smallint check (billing_day between 1 and 31), -- retainers: billed on this day each month
  deadline timestamptz,                                      -- one-time projects
  account_manager_id uuid references public.profiles(id),
  ads_lead_id uuid references public.profiles(id),
  drive_folder_url text,
  notes text,
  created_at timestamptz not null default now(),
  constraint retainer_has_billing_day check (type <> 'retainer' or billing_day is not null),
  constraint one_time_has_deadline check (type <> 'one_time' or deadline is not null)
);

alter table public.profiles
  add constraint profiles_client_fk foreign key (client_id) references public.clients(id) on delete set null;

create table public.client_assignments (
  client_id uuid not null references public.clients(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  primary key (client_id, profile_id)
);

-- Money is kept in its own table so finance access is enforced by the database.
create table public.client_finance (
  client_id uuid primary key references public.clients(id) on delete cascade,
  monthly_fee numeric(12,3),
  project_fee numeric(12,3),
  currency text not null default 'KWD',
  updated_at timestamptz not null default now()
);

-- ───────────── Helper functions (used by the security rules) ─────────────
create or replace function public.my_role_kind() returns public.role_kind
language sql stable security definer set search_path = public as $$
  select r.kind from profiles p join roles r on r.id = p.role_id
  where p.id = auth.uid() and p.is_active
$$;

create or replace function public.is_owner() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.my_role_kind() = 'owner', false)
$$;

create or replace function public.module_access(m public.app_module) returns public.access_level
language sql stable security definer set search_path = public as $$
  select case
    when public.is_owner() then 'edit'::public.access_level
    else coalesce((
      select rp.access from profiles p
      join role_permissions rp on rp.role_id = p.role_id and rp.module = m
      where p.id = auth.uid() and p.is_active
    ), 'none'::public.access_level)
  end
$$;

create or replace function public.can_see_client(cid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select case public.my_role_kind()
    when 'owner' then true
    when 'client' then exists (select 1 from profiles where id = auth.uid() and client_id = cid)
    when 'staff' then
      public.module_access('clients') <> 'none' and (
        exists (select 1 from profiles where id = auth.uid() and client_scope = 'all')
        or exists (select 1 from client_assignments where client_id = cid and profile_id = auth.uid())
      )
    else false
  end
$$;

-- New sign-ups get a profile with no role. The owner assigns one before they see anything.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, email, full_name)
  values (new.id, new.email, new.raw_user_meta_data->>'full_name');
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ───────────── Row-level security ─────────────
alter table public.roles enable row level security;
alter table public.role_permissions enable row level security;
alter table public.role_hidden_fields enable row level security;
alter table public.profiles enable row level security;
alter table public.clients enable row level security;
alter table public.client_assignments enable row level security;
alter table public.client_finance enable row level security;

-- Roles and permissions: staff can read them (the app needs them); only the owner changes them.
create policy roles_read on public.roles for select to authenticated
  using (public.my_role_kind() in ('owner', 'staff'));
create policy roles_owner_write on public.roles for all to authenticated
  using (public.is_owner()) with check (public.is_owner());

create policy perms_read on public.role_permissions for select to authenticated
  using (public.my_role_kind() in ('owner', 'staff'));
create policy perms_owner_write on public.role_permissions for all to authenticated
  using (public.is_owner()) with check (public.is_owner());

create policy hidden_read on public.role_hidden_fields for select to authenticated
  using (public.my_role_kind() in ('owner', 'staff'));
create policy hidden_owner_write on public.role_hidden_fields for all to authenticated
  using (public.is_owner()) with check (public.is_owner());

-- Profiles: everyone sees their own; staff see team profiles; only the owner edits roles and access.
create policy profiles_self on public.profiles for select to authenticated
  using (id = auth.uid());
create policy profiles_team on public.profiles for select to authenticated
  using (public.my_role_kind() in ('owner', 'staff') and client_id is null);
create policy profiles_owner_read on public.profiles for select to authenticated
  using (public.is_owner());
create policy profiles_owner_write on public.profiles for update to authenticated
  using (public.is_owner()) with check (public.is_owner());
create policy profiles_self_name on public.profiles for update to authenticated
  using (id = auth.uid())
  with check (
    id = auth.uid()
    and role_id is not distinct from (select role_id from public.profiles where id = auth.uid())
    and client_scope = (select client_scope from public.profiles where id = auth.uid())
    and client_id is not distinct from (select client_id from public.profiles where id = auth.uid())
    and is_active = (select is_active from public.profiles where id = auth.uid())
  );

-- Clients
create policy clients_read on public.clients for select to authenticated
  using (public.can_see_client(id));
create policy clients_insert on public.clients for insert to authenticated
  with check (public.module_access('clients') = 'edit' and public.my_role_kind() in ('owner', 'staff'));
create policy clients_update on public.clients for update to authenticated
  using (public.module_access('clients') = 'edit' and public.can_see_client(id) and public.my_role_kind() in ('owner', 'staff'))
  with check (public.module_access('clients') = 'edit' and public.my_role_kind() in ('owner', 'staff'));
create policy clients_delete on public.clients for delete to authenticated
  using (public.is_owner());

create policy assignments_read on public.client_assignments for select to authenticated
  using (public.my_role_kind() in ('owner', 'staff') and public.can_see_client(client_id));
create policy assignments_write on public.client_assignments for all to authenticated
  using (public.module_access('clients') = 'edit' and public.my_role_kind() in ('owner', 'staff'))
  with check (public.module_access('clients') = 'edit' and public.my_role_kind() in ('owner', 'staff'));

-- Finance: owner, or a role given finance access. Never clients.
create policy finance_read on public.client_finance for select to authenticated
  using (public.my_role_kind() in ('owner', 'staff') and public.module_access('finance') <> 'none');
create policy finance_write on public.client_finance for all to authenticated
  using (public.my_role_kind() in ('owner', 'staff') and public.module_access('finance') = 'edit')
  with check (public.my_role_kind() in ('owner', 'staff') and public.module_access('finance') = 'edit');

-- ───────────── Default roles and permissions ─────────────
insert into public.roles (name, kind, is_system) values
  ('Owner', 'owner', true),
  ('Project manager', 'staff', false),
  ('Account manager', 'staff', false),
  ('Ads team', 'staff', false),
  ('Content team', 'staff', false),
  ('Influencer team', 'staff', false),
  ('Appointment setter', 'staff', false),
  ('Sales rep', 'staff', false),
  ('Client', 'client', true);

-- Defaults Nafi can change on the Permissions screen. Unlisted modules = none.
insert into public.role_permissions (role_id, module, access)
select r.id, p.module::public.app_module, p.access::public.access_level
from public.roles r
join (values
  ('Project manager', 'clients', 'edit'), ('Project manager', 'deliverables', 'edit'), ('Project manager', 'tasks', 'edit'),
  ('Project manager', 'production', 'edit'), ('Project manager', 'calendar', 'edit'), ('Project manager', 'creators', 'edit'),
  ('Project manager', 'requests', 'edit'), ('Project manager', 'dashboard', 'view'), ('Project manager', 'sops', 'edit'),
  ('Project manager', 'time', 'view'), ('Project manager', 'crm', 'view'),
  ('Account manager', 'clients', 'edit'), ('Account manager', 'deliverables', 'edit'), ('Account manager', 'tasks', 'edit'),
  ('Account manager', 'production', 'view'), ('Account manager', 'calendar', 'edit'), ('Account manager', 'requests', 'edit'),
  ('Account manager', 'creators', 'view'), ('Account manager', 'sops', 'view'),
  ('Ads team', 'clients', 'view'), ('Ads team', 'tasks', 'edit'), ('Ads team', 'production', 'view'),
  ('Ads team', 'calendar', 'view'), ('Ads team', 'sops', 'view'),
  ('Content team', 'clients', 'view'), ('Content team', 'tasks', 'edit'), ('Content team', 'production', 'edit'),
  ('Content team', 'calendar', 'view'), ('Content team', 'sops', 'view'),
  ('Influencer team', 'clients', 'view'), ('Influencer team', 'tasks', 'edit'), ('Influencer team', 'creators', 'edit'),
  ('Influencer team', 'deliverables', 'view'), ('Influencer team', 'sops', 'view'),
  ('Appointment setter', 'crm', 'edit'), ('Appointment setter', 'tasks', 'edit'), ('Appointment setter', 'sops', 'view'),
  ('Sales rep', 'crm', 'edit'), ('Sales rep', 'tasks', 'edit'), ('Sales rep', 'clients', 'view'), ('Sales rep', 'sops', 'view')
) as p(role_name, module, access) on p.role_name = r.name;

-- Money fields hidden from every staff role by default.
insert into public.role_hidden_fields (role_id, field)
select r.id, f.field
from public.roles r
cross join (values ('package_price'), ('billing_amount'), ('deal_value'), ('creator_fee')) as f(field)
where r.kind = 'staff';
