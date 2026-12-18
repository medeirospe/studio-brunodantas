-- Requer as tabelas e funções da integração existente. PostgreSQL 14+.
begin;

-- 0..6 = domingo a sábado, breaks = pausas diárias, AAAA-MM-DD = exceção.
-- Cada período é [início, fim) em minutos após a meia-noite de São Paulo.
create table public.studio_schedule (
  id smallint primary key default 1 check (id = 1),
  revision integer not null default 0 check (revision >= 0),
  rules jsonb not null default '{}'::jsonb check (jsonb_typeof(rules) = 'object')
);
insert into public.studio_schedule default values;

alter table public.studio_schedule enable row level security;
revoke all on public.studio_schedule from public, anon, authenticated;
grant select on public.studio_schedule to anon, authenticated;
grant update (rules, revision) on public.studio_schedule to authenticated;
create policy read_studio_schedule on public.studio_schedule
  for select to anon, authenticated using (true);
create policy manage_studio_schedule on public.studio_schedule
  for update to authenticated
  using ((select public.is_studio_admin()))
  with check ((select public.is_studio_admin()));

create function public.validate_studio_schedule()
returns trigger language plpgsql set search_path = ''
as $$
declare
  rule_key text;
  periods jsonb;
  pair jsonb;
  first_minute integer;
  last_minute integer;
begin
  if new.revision is distinct from old.revision + 1 then
    raise exception 'A agenda mudou. Atualize a página e tente novamente.';
  end if;
  for rule_key, periods in select * from jsonb_each(new.rules) loop
    if rule_key ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
      perform rule_key::date; -- recusa também datas inexistentes
    elsif rule_key <> 'breaks' and rule_key !~ '^[0-6]$' then
      raise exception 'Identificador de horário inválido.';
    end if;
    if jsonb_typeof(periods) <> 'array' then
      raise exception 'Informe uma lista de períodos.';
    end if;
    last_minute := 0;
    for pair in select value from jsonb_array_elements(periods) loop
      if jsonb_typeof(pair) <> 'array' or jsonb_array_length(pair) <> 2
        or jsonb_typeof(pair -> 0) <> 'number' or jsonb_typeof(pair -> 1) <> 'number' then
        raise exception 'Cada período precisa de início e fim em minutos.';
      end if;
      first_minute := (pair ->> 0)::integer;
      if first_minute < last_minute or first_minute % 15 <> 0 then
        raise exception 'Confira a ordem dos períodos e os inícios a cada 15 minutos.';
      end if;
      last_minute := (pair ->> 1)::integer;
      if last_minute <= first_minute or last_minute > 1439 then
        raise exception 'Confira o horário de término do período.';
      end if;
    end loop;
  end loop;
  return new;
end;
$$;

create trigger validate_studio_schedule before update on public.studio_schedule
  for each row execute function public.validate_studio_schedule();

-- Feriados nacionais, estaduais e municipais da cidade de São Paulo.
-- A Páscoa gregoriana (Meeus/Jones/Butcher) determina os dois feriados móveis.
create function public.studio_holiday(day_date date)
returns boolean language plpgsql immutable strict set search_path = ''
as $$
declare
  y integer := extract(year from day_date)::integer;
  a integer := y % 19;
  b integer := y / 100;
  c integer := y % 100;
  f integer := (b + 8) / 25;
  g integer := (b - f + 1) / 3;
  h integer := (19 * a + b - b / 4 - g + 15) % 30;
  l integer := (32 + 2 * (b % 4) + 2 * (c / 4) - h - c % 4) % 7;
  m integer := (a + 11 * h + 22 * l) / 451;
  n integer := h + l - 7 * m + 114;
  easter date := make_date(y, n / 31, n % 31 + 1);
begin
  return day_date in (easter - 2, easter + 60)
    or extract(month from day_date) * 100 + extract(day from day_date)
       in (101, 125, 421, 501, 709, 907, 1012, 1102, 1115, 1120, 1225);
end;
$$;

-- range_agg une períodos contíguos. A lista vazia representa um dia fechado.
create function public.studio_periods(periods jsonb)
returns int4multirange language sql immutable strict set search_path = ''
as $$
  select coalesce(range_agg(int4range((value ->> 0)::integer, (value ->> 1)::integer)),
                  '{}'::int4multirange)
  from jsonb_array_elements(periods)
$$;

create function public.check_studio_booking()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  config jsonb;
  local_start timestamp := new.inicio at time zone 'America/Sao_Paulo';
  local_end timestamp := new.fim at time zone 'America/Sao_Paulo';
  date_key text := to_char(local_start, 'YYYY-MM-DD');
  weekday integer := extract(dow from local_start)::integer;
  available int4multirange;
  slot int4range;
begin
  -- Mudanças na agenda não cancelam ou impedem concluir reservas existentes.
  if new.situacao = 'cancelled' then return new; end if;
  if tg_op = 'UPDATE' and old.situacao <> 'cancelled'
    and (old.inicio, old.fim, old.profissional_id)
      is not distinct from (new.inicio, new.fim, new.profissional_id) then
    return new;
  end if;
  if local_start is null or local_end is null or local_start >= local_end
    or local_start::date <> local_end::date
    or extract(minute from local_start)::integer % 15 <> 0
    or extract(second from local_start) <> 0 or extract(second from local_end) <> 0 then
    raise exception 'Confira os horários de início e término do atendimento.';
  end if;
  slot := int4range((extract(epoch from local_start::time) / 60)::integer,
                    (extract(epoch from local_end::time) / 60)::integer);

  -- Serializa com edições da agenda até o fim da transação da reserva.
  select rules into strict config from public.studio_schedule where id = 1 for share;
  if config ? date_key then
    available := public.studio_periods(config -> date_key);
  elsif public.studio_holiday(local_start::date) then
    available := '{}'::int4multirange;
  else
    available := public.studio_periods(coalesce(config -> weekday::text,
      case
        when weekday = 2 then '[[600,1080]]'::jsonb
        when weekday = 3 then '[[600,1140]]'::jsonb
        when weekday in (4, 5) then '[[480,1200]]'::jsonb
        when weekday = 6 then '[[480,1080]]'::jsonb
        else '[]'::jsonb
      end))
      - public.studio_periods(coalesce(config -> 'breaks', '[]'::jsonb));
  end if;
  if not (available @> slot) then
    raise exception 'Este horário não está disponível na agenda do salão.';
  end if;
  return new;
end;
$$;

revoke execute on function public.check_studio_booking(), public.validate_studio_schedule(),
  public.studio_periods(jsonb), public.studio_holiday(date) from public, anon, authenticated;

-- AFTER considera o horário de término já calculado pelas regras da reserva.
create trigger check_studio_booking after insert or update on public.agendamentos
  for each row execute function public.check_studio_booking();

commit;
