-- Grupos personales (#18): los de una sola persona que anota sus gastos. Usan
-- las mismas tablas que los compartidos; el tipo cambia qué muestra la app.

-- Los grupos existentes quedan como compartidos.
alter table public.groups
  add column kind text not null default 'shared'
    check (kind in ('shared', 'personal'));

-- El tipo no vuelve de personal a compartido: quien se sumara vería todos los
-- gastos anteriores, y se repartirían también con esa persona.
--
-- Un grupo pasa a personal solo si tiene un único miembro (cuentan también
-- los dados de baja, que pueden tener gastos). El update ya bloqueó la fila
-- del grupo, así que nadie puede estar uniéndose a la vez (ver join_group).
create function public.check_group_kind()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.kind = 'personal' then
    raise exception 'Un grupo personal no se puede compartir. Creá otro grupo.';
  end if;

  if (
    select count(*) from public.group_members where group_id = new.id
  ) > 1 then
    raise exception 'Solo puede ser personal un grupo donde estás solo.';
  end if;
  return new;
end;
$$;

revoke execute on function public.check_group_kind()
  from public, anon, authenticated;

create trigger groups_check_kind
  before update on public.groups
  for each row
  when (new.kind is distinct from old.kind)
  execute function public.check_group_kind();

-- Se borra la versión de un parámetro para que la llamada no sea ambigua. Las
-- apps ya instaladas mandan solo group_name y siguen creando compartidos.
drop function public.create_group(text);

create function public.create_group(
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

  insert into public.categories (group_id, name)
  select g.id, unnest(array[
    'Supermercado', 'Alquiler y expensas', 'Servicios', 'Limpieza',
    'Comida afuera', 'Hogar', 'Transporte', 'Otros'
  ]);

  return g;
end;
$$;

revoke execute on function public.create_group(text, text) from public, anon;
grant execute on function public.create_group(text, text) to authenticated;

-- Igual que antes, pero no deja unirse a un grupo personal. `for share`
-- espera si justo están cambiando el tipo del grupo.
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

  if g.kind = 'personal' then
    raise exception 'Ese grupo es personal: no se puede sumar nadie.';
  end if;

  insert into public.group_members (group_id, user_id)
  values (g.id, auth.uid())
  on conflict do nothing;

  return g;
end;
$$;
