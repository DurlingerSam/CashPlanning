-- CashPlanning: basistabellen met Row Level Security (RLS)
-- Uitgangspunt: gegevens horen bij een huishouden, niet bij een persoon.

-- 1. TABELLEN ---------------------------------------------------------------

create table public.huishoudens (
  id uuid primary key default gen_random_uuid(),
  naam text not null check (char_length(naam) between 1 and 100),
  aangemaakt_op timestamptz not null default now()
);

-- Wie hoort bij welk huishouden? Hier kijkt RLS naar.
create table public.leden (
  huishouden_id uuid not null references public.huishoudens (id) on delete cascade,
  gebruiker_id uuid not null references auth.users (id) on delete cascade,
  toegevoegd_op timestamptz not null default now(),
  primary key (huishouden_id, gebruiker_id)
);
create index leden_gebruiker_idx on public.leden (gebruiker_id);

create table public.categorieen (
  id uuid primary key default gen_random_uuid(),
  huishouden_id uuid not null references public.huishoudens (id) on delete cascade,
  naam text not null check (char_length(naam) between 1 and 50),
  soort text not null check (soort in ('inkomst', 'uitgave')),
  unique (huishouden_id, naam),
  unique (id, huishouden_id) -- nodig voor de dubbele verwijzingen hieronder
);

-- Bedragen in hele centen: inkomsten positief, uitgaven negatief.
create table public.transacties (
  id uuid primary key default gen_random_uuid(),
  huishouden_id uuid not null references public.huishoudens (id) on delete cascade,
  categorie_id uuid not null,
  datum date not null default current_date,
  omschrijving text not null default '' check (char_length(omschrijving) <= 200),
  bedrag_centen integer not null check (bedrag_centen <> 0),
  aangemaakt_op timestamptz not null default now(),
  -- De categorie moet van hetzelfde huishouden zijn.
  foreign key (categorie_id, huishouden_id)
    references public.categorieen (id, huishouden_id)
);
create index transacties_huishouden_datum_idx
  on public.transacties (huishouden_id, datum);
create index transacties_categorie_idx on public.transacties (categorie_id);

create table public.budgetten (
  id uuid primary key default gen_random_uuid(),
  huishouden_id uuid not null references public.huishoudens (id) on delete cascade,
  categorie_id uuid not null,
  maand date not null check (extract(day from maand) = 1), -- altijd de 1e
  bedrag_centen integer not null check (bedrag_centen >= 0),
  unique (categorie_id, maand),
  foreign key (categorie_id, huishouden_id)
    references public.categorieen (id, huishouden_id) on delete cascade
);
create index budgetten_huishouden_idx on public.budgetten (huishouden_id);

-- 2. HULPFUNCTIE: ben ik lid van dit huishouden? ----------------------------
-- Staat in een apart schema, zodat hij niet via de API bereikbaar is.

create schema if not exists private;

create function private.is_lid(p_huishouden_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.leden
    where huishouden_id = p_huishouden_id
      and gebruiker_id = (select auth.uid())
  );
$$;

revoke all on function private.is_lid(uuid) from public;
grant usage on schema private to authenticated;
grant execute on function private.is_lid(uuid) to authenticated;

-- 3. ROW LEVEL SECURITY: welke RIJEN mag je zien en wijzigen? ----------------

alter table public.huishoudens enable row level security;
alter table public.leden enable row level security;
alter table public.categorieen enable row level security;
alter table public.transacties enable row level security;
alter table public.budgetten enable row level security;

create policy "Leden zien hun huishouden" on public.huishoudens
  for select to authenticated using (private.is_lid(id));

create policy "Leden wijzigen hun huishouden" on public.huishoudens
  for update to authenticated
  using (private.is_lid(id)) with check (private.is_lid(id));

create policy "Leden zien medeleden" on public.leden
  for select to authenticated using (private.is_lid(huishouden_id));

create policy "Leden beheren categorieen" on public.categorieen
  for all to authenticated
  using (private.is_lid(huishouden_id)) with check (private.is_lid(huishouden_id));

create policy "Leden beheren transacties" on public.transacties
  for all to authenticated
  using (private.is_lid(huishouden_id)) with check (private.is_lid(huishouden_id));

create policy "Leden beheren budgetten" on public.budgetten
  for all to authenticated
  using (private.is_lid(huishouden_id)) with check (private.is_lid(huishouden_id));

-- 4. RECHTEN: welke HANDELINGEN zijn toegestaan? -----------------------------
-- anon = niet ingelogd (mag niets), authenticated = ingelogd.

revoke all on public.huishoudens, public.leden, public.categorieen,
  public.transacties, public.budgetten from anon, authenticated;

grant select, update (naam) on public.huishoudens to authenticated;
grant select on public.leden to authenticated; -- niemand voegt zichzelf toe
grant select, insert, update, delete
  on public.categorieen, public.transacties, public.budgetten to authenticated;

-- 5. HUISHOUDEN AANMAKEN ----------------------------------------------------
-- Maakt het huishouden en je lidmaatschap in een keer aan.

create function public.maak_huishouden(p_naam text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  nieuw_id uuid;
begin
  if (select auth.uid()) is null then
    raise exception 'Je moet ingelogd zijn';
  end if;

  insert into public.huishoudens (naam) values (p_naam) returning id into nieuw_id;
  insert into public.leden (huishouden_id, gebruiker_id)
    values (nieuw_id, (select auth.uid()));
  return nieuw_id;
end;
$$;

revoke all on function public.maak_huishouden(text) from public, anon;
grant execute on function public.maak_huishouden(text) to authenticated;
