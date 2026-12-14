-- ════════════════════════════════════════════════════════════════════════════
-- ORODJA: RAZDELKI NA SPLETU + PROTIŠABLONE (povpraševanje s prilogami)
-- Zaženi enkrat v Supabase → SQL Editor. Večkratni zagon je varen.
-- ════════════════════════════════════════════════════════════════════════════

-- 1) Razdelek na spletu pri družini: aluminij, pvc, jeklo, les, vpenjala, maziva (lahko več)
alter table public.druzine add column if not exists splet_razdelki text[] not null default '{}';

-- Začetna razvrstitev obstoječih družin po materialu / kategoriji (samo kjer razdelek še ni nastavljen)
update public.druzine d set splet_razdelki = (
  select coalesce(array_agg(distinct r), '{}') from (
    select case
      when m in ('Aluminij','Barvne kovine','Alucobond') then 'aluminij'
      when m = 'PVC' then 'pvc' when m = 'Jeklo' then 'jeklo' when m = 'Les' then 'les' end as r
    from unnest(coalesce(d.material, '{}')) m
    union all select 'vpenjala' where d.kategorija = 'Vpenjala'
  ) x where r is not null)
where coalesce(array_length(d.splet_razdelki, 1), 0) = 0;

-- 2) Povpraševanja: podrobnosti (npr. profil in stroj pri protišablonah) in priloge (risbe, fotografije)
alter table public.povprasevanja add column if not exists podrobnosti jsonb;
alter table public.povprasevanja add column if not exists priloge jsonb not null default '[]'::jsonb;

-- 3) Zasebna shramba za priloge. Nalaga samo Edge funkcija, berejo samo zaposleni.
insert into storage.buckets (id, name, public, file_size_limit)
values ('povprasevanja', 'povprasevanja', false, 5242880)
on conflict (id) do update set public = false;

drop policy if exists "povprasevanja priloge zaposleni" on storage.objects;
create policy "povprasevanja priloge zaposleni" on storage.objects
  for select to authenticated
  using (bucket_id = 'povprasevanja' and public.je_zaposlen());

-- 4) Katalog za splet: doda razdelke (zaloga ostane kot doslej)
create or replace function public.splet_katalog()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  with nast as (
    select coalesce((select splet_zaloga from public.podjetje limit 1), 'ne') as nacin
  )
  select coalesce(jsonb_agg(x.j order by x.kategorija, x.koda), '[]'::jsonb)
  from (
    select d.kategorija, d.koda, jsonb_build_object(
      'id', d.id,
      'proizvajalec', d.proizvajalec,
      'koda', d.koda,
      'kategorija', d.kategorija,
      'razdelki', coalesce(d.splet_razdelki, '{}'),
      'naziv', jsonb_build_object('sl', d.naziv_slo, 'en', d.naziv_eng, 'it', d.naziv_ita, 'hr', d.naziv_hrv),
      'opis',  jsonb_build_object('sl', d.opis_slo,  'en', d.opis_eng,  'it', d.opis_ita,  'hr', d.opis_hrv),
      'obdelava', d.obdelava, 'vpenjanje', d.vpenjanje, 'fiksiranje', d.fiksiranje, 'tip', d.tip,
      'material', d.material, 'stroj', d.stroj, 'proizvajalec_stroja', d.proizvajalec_stroja,
      'stolpci', d.stolpci, 'slika', d.slika_url, 'skica', d.skica_url,
      'izvedbe', (
        select coalesce(jsonb_agg(jsonb_build_object(
                 'koda', a.koda_dobavitelja,
                 'lastnosti', a.lastnosti,
                 'povprasevanje', a.splet_povprasevanje,
                 'cena_prikazana', a.splet_prikazi_ceno
               ) || case (select nacin from nast)
                      when 'kolicina' then jsonb_build_object('zaloga', greatest(floor(coalesce(nullif(a.zaloga::text, '')::numeric, 0)), 0))
                      when 'status'   then jsonb_build_object('zaloga', coalesce(nullif(a.zaloga::text, '')::numeric, 0) > 0)
                      else '{}'::jsonb
                    end
               order by (a.lastnosti->>'premer')::numeric nulls last, a.koda_dobavitelja), '[]'::jsonb)
        from public.artikli a
        where a.druzina_id = d.id and a.splet_objavi
      )
    ) as j
    from public.druzine d
    where d.splet_objavi
      and exists (select 1 from public.artikli a where a.druzina_id = d.id and a.splet_objavi)
  ) x;
$$;

revoke all on function public.splet_katalog() from public;
grant execute on function public.splet_katalog() to anon, authenticated;

-- Preverjanje
select koda, kategorija, material, splet_razdelki from public.druzine order by koda;
