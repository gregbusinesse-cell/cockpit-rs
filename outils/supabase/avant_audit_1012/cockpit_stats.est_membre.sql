-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION cockpit_stats.est_membre()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) = false
    and exists (
      select 1 from jsonb_array_elements(case when jsonb_typeof(auth.jwt() -> 'amr') = 'array'
                                              then auth.jwt() -> 'amr' else '[]'::jsonb end) a
      where a ->> 'method' in ('otp', 'magiclink'))
    and exists (
      select 1 from auth.users u join cockpit_stats.membre m on m.email = lower(u.email) and m.actif
      where u.id = auth.uid() and u.email_confirmed_at is not null and not coalesce(u.is_anonymous, false)
        and u.deleted_at is null and (u.banned_until is null or u.banned_until < now()))
$function$
;
