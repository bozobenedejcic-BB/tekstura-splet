-- ════════════════════════════════════════════════════════════════════════════
-- ZALOGA ORODIJ NA SPLETNI STRANI (vklop/izklop v aplikaciji: Zaloge → Zaloga na spletni strani)
--   'ne'       → zaloga se na spletu ne prikaže (privzeto)
--   'status'   → samo »Na zalogi« / »Po naročilu«
--   'kolicina' → točna količina (npr. »5 kos«), pri 0 »Po naročilu«
-- Na splet gre SAMO količina iz artikli.zaloga — nabavne cene in vrednost zaloge ne.
-- Zaženi v Supabase → SQL Editor. Večkratni zagon je varen.
-- ════════════════════════════════════════════════════════════════════════════

alter table public.podjetje add column if not exists splet_zaloga text not null default 'ne';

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

-- Preverjanje: šifra, zaloga v bazi in kaj vidi splet
select e->>'koda' as druzina, i->>'koda' as izvedba, i->'zaloga' as splet_zaloga
from jsonb_array_elements(public.splet_katalog()) e, jsonb_array_elements(e->'izvedbe') i
limit 20;
