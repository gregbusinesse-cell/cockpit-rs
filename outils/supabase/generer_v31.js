// Génère cockpit_stats_v31_liens_robots.sql depuis avant_audit_1012/cockpit_stats.liens_calculer.sql.
// Usage : node outils/supabase/generer_v31.js > outils/supabase/cockpit_stats_v31_liens_robots.sql
const fs = require("fs");
const path = require("path");
const def = fs.readFileSync(path.join(__dirname, "avant_audit_1012", "cockpit_stats.liens_calculer.sql"), "utf8")
  .replace(/^--.*\n/, "").replace(/;\n$/, "");
const regles = [
  [`  with vrais as (`,
   `  with robots as (
    -- un même navigateur (user-agent) sur 3 liens ou plus le même jour : un robot qui parcourt les bios (6 au 8/12)
    select (c.created_at at time zone 'Europe/Paris')::date jour, c.user_agent from public.link_clicks c
    where not c.is_bot and c.source not like 'test-%' and c.user_agent is not null
    group by 1, 2 having count(distinct c.source) >= 3
  ),
  vrais as (`],
  [`    select c.source, c.country, c.created_at from public.link_clicks c
    where not c.is_bot and c.source not like 'test-%'`,
   `    select c.source, c.country, c.created_at from public.link_clicks c
    where not c.is_bot and c.source not like 'test-%'
      and not exists (select 1 from robots r where r.user_agent = c.user_agent
                      and r.jour = (c.created_at at time zone 'Europe/Paris')::date)`],
  [`  select jsonb_build_object(
         'comptes', (select j from comptes),`,
   `  select jsonb_build_object(
         'comptes', (select j from comptes),
         -- tous les clics hors robots déclarés et tests, puis ceux retirés comme robots (navigateur sur 3 liens et plus)
         'clics_bruts', (select count(*) from public.link_clicks c where not c.is_bot and c.source not like 'test-%'),
         'clics_robots', (select count(*) from public.link_clicks c where not c.is_bot and c.source not like 'test-%'
             and exists (select 1 from robots r where r.user_agent = c.user_agent and r.jour = (c.created_at at time zone 'Europe/Paris')::date)),`],
];
let s = def;
for (const [a, b] of regles) {
  const n = s.split(a).length - 1;
  if (n !== 1) throw new Error(`liens_calculer : « ${a.slice(0, 60)} » trouvé ${n} fois`);
  s = s.replace(a, b);
}
process.stdout.write(`-- Cockpit v31 : Liens, robots retirés (même navigateur sur 3 liens ou plus le même jour) et clics bruts.
-- Retour : avant_audit_1012/cockpit_stats.liens_calculer.sql. Généré par generer_v31.js.
${s};
select cockpit_stats.liens_calculer();
`);
