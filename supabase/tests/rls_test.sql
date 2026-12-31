-- RLS-test met twee verzonnen gebruikers: Anna en Bob.
-- Geen foutmelding = alles geslaagd. Aan het eind wordt alles teruggedraaid.

begin;

do $$
declare
  anna uuid := gen_random_uuid();
  bob uuid := gen_random_uuid();
  huis_anna uuid;
  huis_bob uuid;
  cat_anna uuid;
  aantal integer;
begin
  insert into auth.users (id, email) values
    (anna, 'anna-' || anna || '@example.com'),
    (bob, 'bob-' || bob || '@example.com');

  -- Anna logt in en maakt gegevens aan
  perform set_config('request.jwt.claims',
    json_build_object('sub', anna, 'role', 'authenticated')::text, true);
  set local role authenticated;
  huis_anna := public.maak_huishouden('Huis van Anna');
  insert into public.categorieen (huishouden_id, naam, soort)
    values (huis_anna, 'Boodschappen', 'uitgave') returning id into cat_anna;
  insert into public.transacties (huishouden_id, categorie_id, bedrag_centen)
    values (huis_anna, cat_anna, -1250);
  insert into public.budgetten (huishouden_id, categorie_id, maand, bedrag_centen)
    values (huis_anna, cat_anna, '2027-01-01', 40000);

  select count(*) into aantal from public.transacties;
  if aantal <> 1 then
    raise exception 'FOUT 1: Anna ziet haar eigen transactie niet';
  end if;

  -- Bob logt in
  perform set_config('request.jwt.claims',
    json_build_object('sub', bob, 'role', 'authenticated')::text, true);
  huis_bob := public.maak_huishouden('Huis van Bob');

  select (select count(*) from public.huishoudens where id = huis_anna)
       + (select count(*) from public.leden where huishouden_id = huis_anna)
       + (select count(*) from public.categorieen)
       + (select count(*) from public.transacties)
       + (select count(*) from public.budgetten)
    into aantal;
  if aantal <> 0 then
    raise exception 'FOUT 2: Bob ziet gegevens van Anna';
  end if;

  update public.transacties set bedrag_centen = -1 where huishouden_id = huis_anna;
  get diagnostics aantal = row_count;
  if aantal <> 0 then
    raise exception 'FOUT 3: Bob kan gegevens van Anna wijzigen';
  end if;

  delete from public.transacties where huishouden_id = huis_anna;
  get diagnostics aantal = row_count;
  if aantal <> 0 then
    raise exception 'FOUT 4: Bob kan gegevens van Anna verwijderen';
  end if;

  aantal := 0;
  begin
    insert into public.categorieen (huishouden_id, naam, soort)
      values (huis_anna, 'Inbraak', 'uitgave');
    aantal := 1;
  exception when insufficient_privilege then null;
  end;
  if aantal = 1 then
    raise exception 'FOUT 5: Bob kan iets toevoegen bij Anna';
  end if;

  begin
    insert into public.leden (huishouden_id, gebruiker_id) values (huis_anna, bob);
    aantal := 1;
  exception when insufficient_privilege then null;
  end;
  if aantal = 1 then
    raise exception 'FOUT 6: Bob kan zichzelf lid maken bij Anna';
  end if;

  begin
    insert into public.transacties (huishouden_id, categorie_id, bedrag_centen)
      values (huis_bob, cat_anna, -100);
    aantal := 1;
  exception when foreign_key_violation then null;
  end;
  if aantal = 1 then
    raise exception 'FOUT 7: Bob kan een categorie van Anna gebruiken';
  end if;

  -- Bezoeker zonder account
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin
    perform 1 from public.transacties;
    aantal := 1;
  exception when insufficient_privilege then null;
  end;
  if aantal = 1 then
    raise exception 'FOUT 8: een bezoeker zonder account heeft toegang';
  end if;
end;
$$;

rollback;
