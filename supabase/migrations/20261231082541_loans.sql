-- Préstamos (#23): plata prestada a personas que no necesitan tener la app.
-- Se guardan en un "grupo" de tipo `loans`, privado, para aprovechar la lista
-- inicial, RLS con is_group_member y el borrado de delete_my_account().

alter table public.groups drop constraint groups_kind_check;
alter table public.groups add constraint groups_kind_check
  check (kind in ('shared', 'personal', 'loans'));

-- El único cambio de tipo permitido es de compartido a personal, con un único
-- miembro. Ver 20261231080846_personal_groups.sql.
create or replace function public.check_group_kind()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.kind <> 'shared' or new.kind <> 'personal' then
    raise exception 'No se puede cambiar el tipo. Creá uno nuevo.';
  end if;

  if (
    select count(*) from public.group_members where group_id = new.id
  ) > 1 then
    raise exception 'Solo puede ser personal un grupo donde estás solo.';
  end if;
  return new;
end;
$$;

-- Igual que antes, pero los préstamos no llevan categorías.
create or replace function public.create_group(
  group_name text,
  group_kind text default 'shared'
)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $$
declare
  g public.groups;
begin
  if auth.uid() is null then
    raise exception 'No autenticado';
  end if;

  insert into public.groups (name, created_by, kind)
  values (group_name, auth.uid(), group_kind)
  returning * into g;

  insert into public.group_members (group_id, user_id)
  values (g.id, auth.uid());

  if g.kind <> 'loans' then
    insert into public.categories (group_id, name)
    select g.id, unnest(array[
      'Supermercado', 'Alquiler y expensas', 'Servicios', 'Limpieza',
      'Comida afuera', 'Hogar', 'Transporte', 'Otros'
    ]);
  end if;

  return g;
end;
$$;

-- Igual que antes, pero solo deja unirse a los compartidos.
create or replace function public.join_group(code text)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $$
declare
  g public.groups;
begin
  if auth.uid() is null then
    raise exception 'No autenticado';
  end if;

  select * into g from public.groups
  where invite_code = upper(trim(code))
  for share;

  if not found then
    raise exception 'Código de invitación inválido';
  end if;

  if g.kind <> 'shared' then
    raise exception 'Ese código es de algo personal: no se puede sumar nadie.';
  end if;

  insert into public.group_members (group_id, user_id)
  values (g.id, auth.uid())
  on conflict do nothing;

  return g;
end;
$$;

-- ---------------------------------------------------------------------------
-- Tablas
-- ---------------------------------------------------------------------------

create table public.loan_people (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups (id) on delete cascade,
  name text not null check (length(trim(name)) > 0),
  unique (group_id, name),
  -- Permite la FK compuesta desde loans para asegurar mismo grupo.
  unique (id, group_id)
);

create table public.loans (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups (id) on delete cascade,
  person_id uuid not null,
  -- true: el usuario prestó. false: le prestaron.
  lent boolean not null,
  amount_cents bigint not null check (amount_cents > 0),
  note text not null default '',
  loaned_on date not null,
  created_at timestamptz not null default now(),
  unique (id, group_id),
  -- Sin cascade: no se puede borrar una persona con préstamos.
  foreign key (person_id, group_id)
    references public.loan_people (id, group_id)
);

create index loans_group_loaned_on_idx
  on public.loans (group_id, loaned_on desc);
create index loans_person_idx on public.loans (person_id, group_id);

create table public.loan_repayments (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null,
  loan_id uuid not null,
  amount_cents bigint not null check (amount_cents > 0),
  repaid_on date not null,
  created_at timestamptz not null default now(),
  foreign key (loan_id, group_id)
    references public.loans (id, group_id) on delete cascade
);

create index loan_repayments_loan_idx
  on public.loan_repayments (loan_id, group_id);
create index loan_repayments_group_idx on public.loan_repayments (group_id);

-- ---------------------------------------------------------------------------
-- Las devoluciones nunca superan el préstamo
-- ---------------------------------------------------------------------------

-- El `for update` hace que dos devoluciones simultáneas del mismo préstamo se
-- validen de a una.
create function public.check_loan_repayment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  loan_cents bigint;
  repaid_cents bigint;
begin
  select amount_cents into loan_cents
  from public.loans
  where id = new.loan_id and group_id = new.group_id
  for update;

  select coalesce(sum(amount_cents), 0) into repaid_cents
  from public.loan_repayments where loan_id = new.loan_id;

  if repaid_cents + new.amount_cents > loan_cents then
    raise exception 'La devolución es mayor a lo que falta. Actualizá y probá de nuevo.';
  end if;
  return new;
end;
$$;

create trigger loan_repayments_check
  before insert on public.loan_repayments
  for each row execute function public.check_loan_repayment();

create function public.check_loan_amount()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.amount_cents < (
    select coalesce(sum(amount_cents), 0)
    from public.loan_repayments where loan_id = new.id
  ) then
    raise exception 'El monto no puede ser menor a lo que ya se devolvió.';
  end if;
  return new;
end;
$$;

create trigger loans_check_amount
  before update on public.loans
  for each row
  when (new.amount_cents <> old.amount_cents)
  execute function public.check_loan_amount();

revoke execute on function public.check_loan_repayment()
  from public, anon, authenticated;
revoke execute on function public.check_loan_amount()
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Permisos y RLS
-- ---------------------------------------------------------------------------

grant select, insert, update, delete on public.loan_people to authenticated;
grant select, insert, update, delete on public.loans to authenticated;
-- Sin update: una devolución mal cargada se borra y se carga de nuevo.
grant select, insert, delete on public.loan_repayments to authenticated;

alter table public.loan_people enable row level security;
alter table public.loans enable row level security;
alter table public.loan_repayments enable row level security;

create policy "loan_people_all" on public.loan_people
  for all to authenticated
  using (public.is_group_member(group_id))
  with check (public.is_group_member(group_id));

create policy "loans_all" on public.loans
  for all to authenticated
  using (public.is_group_member(group_id))
  with check (public.is_group_member(group_id));

create policy "loan_repayments_all" on public.loan_repayments
  for all to authenticated
  using (public.is_group_member(group_id))
  with check (public.is_group_member(group_id));
