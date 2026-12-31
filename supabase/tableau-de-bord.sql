-- Tableau de bord The Analytics : requêtes en LECTURE SEULE, à coller dans Supabase, SQL Editor (une requête à la fois, puis « Run »).
-- Elles ne modifient rien et ne renvoient que des COMPTEURS : aucune adresse e-mail, aucun contenu d'analyse, aucune clé API.
-- Les requêtes 11 et 12 comptent COMPTE PAR COMPTE (numérotés, jamais nommés) : usage annoncé dans la politique de confidentialité depuis la version 415.
-- Astuce : après avoir collé une requête, enregistrez-la (nom en haut de l'éditeur) pour la retrouver chaque jour dans vos requêtes sauvegardées.
-- Ne créez jamais de « vue » ou de fonction à partir de ces requêtes : elles lisent le schéma auth, et une vue publique pourrait être exposée par l'API.

-- ============================================================
-- 1. RÉSUMÉ : où en est le site aujourd'hui (une seule ligne)
-- ============================================================
select
  (select count(*) from auth.users)                                                                  as comptes_total,
  (select count(*) from auth.users where email_confirmed_at is not null)                             as comptes_confirmes,
  (select count(*) from auth.users where created_at > now() - interval '7 days')                     as nouveaux_7j,
  (select count(*) from auth.users where created_at > now() - interval '30 days')                    as nouveaux_30j,
  -- « actifs » = comptes dont les analyses ont réellement changé (la synchro n'écrit que s'il y a du nouveau) ; plus fiable que la dernière connexion,
  -- car l'application garde la session ouverte sans se reconnecter.
  (select count(*) from public.user_data where updated_at > now() - interval '7 days')               as actifs_7j,
  (select count(*) from public.user_data where updated_at > now() - interval '30 days')              as actifs_30j,
  (select coalesce(sum(jsonb_array_length(data->'companies')), 0) from public.user_data
     where jsonb_typeof(data->'companies') = 'array')                                                as analyses_total,
  (select round(avg(jsonb_array_length(data->'companies')), 1) from public.user_data
     where jsonb_typeof(data->'companies') = 'array')                                                as analyses_par_compte,
  (select count(*) from public.shared_analyses)                                                      as liens_partage_actifs,
  pg_size_pretty(pg_total_relation_size('public.user_data'))                                         as taille_donnees_utilisateurs,
  pg_size_pretty(pg_database_size(current_database()))                                               as taille_base_totale;

-- ============================================================
-- 2. INSCRIPTIONS PAR JOUR (30 derniers jours)
-- ============================================================
select date_trunc('day', created_at)::date as jour, count(*) as inscriptions
from auth.users
where created_at > now() - interval '30 days'
group by 1
order by 1 desc;

-- ============================================================
-- 3. COMBIEN D'ANALYSES PAR COMPTE (pour voir si les gens s'en servent vraiment)
-- ============================================================
select
  case when n = 0 then '0 analyse'
       when n <= 2 then '1 à 2'
       when n <= 5 then '3 à 5'
       when n <= 10 then '6 à 10'
       else 'plus de 10' end as tranche,
  count(*) as comptes
from (
  select jsonb_array_length(data->'companies') as n
  from public.user_data
  where jsonb_typeof(data->'companies') = 'array'
) t
group by 1
order by min(n);

-- ============================================================
-- 4. ADOPTION DU PRIX AUTOMATIQUE (présence d'une clé seulement, la clé elle-même n'est jamais lue)
-- ============================================================
select
  count(*)                                                                                     as comptes_avec_donnees,
  count(*) filter (where coalesce(data->'settings'->>'twelveDataApiKey', '') <> '')            as avec_cle_twelve_data,
  count(*) filter (where coalesce(data->'settings'->>'alphaVantageApiKey', '') <> '')          as avec_cle_alpha_vantage
from public.user_data;

-- ============================================================
-- 5. DERNIÈRE ACTIVITÉ : combien de comptes ont eu leur dernière modification tel jour (14 derniers jours)
--    (une ligne par compte, donc chaque compte n'est compté qu'une fois, à la date de sa dernière modification)
-- ============================================================
select date_trunc('day', updated_at)::date as jour_derniere_activite, count(*) as comptes
from public.user_data
where updated_at > now() - interval '14 days'
group by 1
order by 1 desc;

-- ============================================================
-- 6. NOMBRE DE VISITES, Nolan séparé des autres : aujourd'hui, 7 derniers jours, 30 derniers jours, total depuis le début
--    (« aujourd'hui » = depuis minuit, heure de Paris ; une visite = une ouverture du site, une seule par session)
--    Vos visites sont celles envoyées avec l'étiquette « moi » (appareil marqué en ouvrant UNE FOIS https://the-analytics.fr/?moi=1).
--    Les visites faites AVANT ce marquage sont comptées avec les autres (rien ne permet de les reconnaître).
--    (nécessite d'avoir exécuté supabase/visites-setup.sql une fois)
-- ============================================================
select
  case when src = 'moi' then 'Nolan' else 'Autres visiteurs' end as qui,
  count(*) filter (where kind = 'visit' and created_at >= (date_trunc('day', now() at time zone 'Europe/Paris') at time zone 'Europe/Paris')) as aujourdhui,
  count(*) filter (where kind = 'visit' and created_at > now() - interval '7 days')                                                          as sept_derniers_jours,
  count(*) filter (where kind = 'visit' and created_at > now() - interval '30 days')                                                         as trente_derniers_jours,
  count(*) filter (where kind = 'visit')                                                                                                     as total_depuis_le_debut,
  count(*) filter (where kind = 'example')                                                                                                   as exemples_ouverts_total
from public.page_views
group by 1 order by 1;


-- ============================================================
-- 7. FRÉQUENTATION : visites et exemples ouverts, par jour (30 derniers jours), Nolan séparé des autres
--    (nécessite d'avoir exécuté supabase/visites-setup.sql une fois)
-- ============================================================
select created_at::date as jour,
       count(*) filter (where kind = 'visit'   and src <> 'moi') as visites_autres,
       count(*) filter (where kind = 'visit'   and src =  'moi') as visites_nolan,
       count(*) filter (where kind = 'example' and src <> 'moi') as exemples_autres,
       count(*) filter (where kind = 'example' and src =  'moi') as exemples_nolan
from public.page_views
where created_at > now() - interval '30 days'
group by 1 order by 1 desc;

-- ============================================================
-- 8. D'OÙ VIENNENT LES VISITES : par étiquette de lien (?r=nom), sinon par site d'origine ; vos visites apparaissent sous « (Nolan) »
--    Astuce : envoyez à chaque personne un lien différent, par exemple https://the-analytics.fr/?r=julie
-- ============================================================
select case when src = 'moi' then '(Nolan)' else coalesce(nullif(src, ''), '(sans étiquette)') end as lien,
       case when src = 'moi' then '(Nolan)' else coalesce(nullif(ref, ''), '(direct)') end         as site_origine,
       count(*) filter (where kind = 'visit')        as visites,
       count(*) filter (where kind = 'example')      as exemples_ouverts,
       max(created_at)                               as derniere_visite
from public.page_views
group by 1, 2 order by visites desc, derniere_visite desc;

-- ============================================================
-- 9. APPAREILS ET LANGUES (sans vos visites)
-- ============================================================
select device as appareil, lang as langue, standalone as application_installee, count(*) as visites
from public.page_views where kind = 'visit' and src <> 'moi'
group by 1, 2, 3 order by visites desc;

-- ============================================================
-- 10. VISITES DEPUIS UNE DATE (remplacez la date), Nolan séparé des autres : pour repartir de zéro
--     une fois votre appareil marqué (les visites d'avant le marquage ne peuvent pas être séparées)
-- ============================================================
select case when src = 'moi' then 'Nolan' else 'Autres visiteurs' end as qui,
       count(*) filter (where kind = 'visit')   as visites,
       count(*) filter (where kind = 'example') as exemples_ouverts,
       min(created_at)                          as premiere,
       max(created_at)                          as derniere
from public.page_views
where created_at >= '2026-11-23 00:00:00+01'
group by 1 order by 1;
-- ============================================================
-- 11. ACTIVITÉ COMPTE PAR COMPTE : est-ce que chacun se sert vraiment de l'outil ?
--     Les comptes sont numérotés dans l'ordre d'inscription (le n° 1 est le plus ancien) : ni e-mail, ni nom d'entreprise, ni contenu.
--     jours_ouverts = jours où l'application a été ouverte avec au moins une analyse notée (elle garde une note par jour et par analyse)
--     cases_30j = cases remplies ou modifiées ces 30 derniers jours : le meilleur signe d'une vraie utilisation
-- ============================================================
with comptes as (
  select u.id, u.created_at, row_number() over (order by u.created_at) as num, d.updated_at,
         case when jsonb_typeof(d.data->'companies') = 'array' then d.data->'companies' else '[]'::jsonb end as cs
  from auth.users u left join public.user_data d on d.user_id = u.id
), fiches as (
  select k.id, c from comptes k cross join lateral jsonb_array_elements(k.cs) as c
  where coalesce(c->>'name', '') not like '%(exemple)'
), jours as (
  select f.id, count(distinct h->>'d') as total,
         count(distinct h->>'d') filter (where h->>'d' >= to_char(now() - interval '30 days', 'YYYY-MM-DD')) as j30
  from fiches f cross join lateral jsonb_array_elements(case when jsonb_typeof(f.c->'scoreHist') = 'array' then f.c->'scoreHist' else '[]'::jsonb end) as h
  group by f.id
), cases as (
  select f.id, count(*) as j30
  from fiches f cross join lateral jsonb_each(case when jsonb_typeof(f.c->'fTs') = 'object' then f.c->'fTs' else '{}'::jsonb end) as t
  where jsonb_typeof(t.value) = 'number' and t.value::text::numeric > extract(epoch from now() - interval '30 days') * 1000
  group by f.id
), nb as (
  select id, count(*) as analyses,
         count(*) filter (where c->>'createdAt' >= to_char(now() - interval '30 days', 'YYYY-MM-DD')) as j30
  from fiches group by id
)
select 'Compte ' || k.num                      as compte,
       k.created_at::date                      as inscrit_le,
       k.updated_at::date                      as derniere_activite,
       current_date - k.updated_at::date       as jours_sans_activite,
       coalesce(nb.analyses, 0)                as analyses,
       coalesce(nb.j30, 0)                     as creees_30j,
       coalesce(cases.j30, 0)                  as cases_30j,
       coalesce(jours.j30, 0)                  as jours_ouverts_30j,
       coalesce(jours.total, 0)                as jours_ouverts_total
from comptes k
left join nb on nb.id = k.id left join jours on jours.id = k.id left join cases on cases.id = k.id
order by k.num;

-- ============================================================
-- 12. COMMENT ILS S'EN SERVENT : fonctions utilisées, compte par compte (même numérotation que la requête 11)
--     Uniquement des nombres : combien d'analyses utilisent chaque fonction, jamais ce qui y est écrit.
-- ============================================================
with comptes as (
  select u.id, row_number() over (order by u.created_at) as num, d.data->'settings' as st,
         case when jsonb_typeof(d.data->'companies') = 'array' then d.data->'companies' else '[]'::jsonb end as cs
  from auth.users u left join public.user_data d on d.user_id = u.id
)
select 'Compte ' || k.num as compte,
       count(c)                                                                                        as analyses,
       count(c) filter (where c->'position'->>'active' = 'true')                                       as positions,
       count(c) filter (where coalesce(c->'fields'->'personnelle'->>'decision', '') <> '')             as avec_decision,
       count(c) filter (where coalesce(c->'fields'->'personnelle'->>'these', '') <> '')                as avec_these,
       count(c) filter (where coalesce(c->'fields'->'personnelle'->>'prixAchatCible', '') <> '')       as avec_prix_cible,
       count(c) filter (where jsonb_typeof(c->'alerts') = 'array' and c->'alerts' <> '[]'::jsonb)      as avec_alerte,
       count(c) filter (where coalesce(c->'fields'->'identite'->>'prochainRapport', '') <> '')         as avec_date_rapport,
       count(c) filter (where jsonb_typeof(c->'closedTrades') = 'array' and c->'closedTrades' <> '[]'::jsonb) as avec_vente,
       (select count(*) from public.shared_analyses s where s.owner_id = k.id)                         as liens_partage,
       case when jsonb_typeof(k.st->'learnRead') = 'array' then jsonb_array_length(k.st->'learnRead') else 0 end as chapitres_lus,
       case when coalesce(k.st->>'twelveDataApiKey', '') <> '' or coalesce(k.st->>'alphaVantageApiKey', '') <> '' then 'oui' else 'non' end as prix_automatique
from comptes k
left join lateral jsonb_array_elements(k.cs) as c on coalesce(c->>'name', '') not like '%(exemple)'
group by k.id, k.num, k.st
order by k.num;