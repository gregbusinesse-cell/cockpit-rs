-- Migration : table cockpit_vision, rapport quotidien Claude pour l'onglet Vision.
-- Appliquee le 08/12/2026 sur riudbtyyqehibxomwhnn.
-- Lecture par le Cockpit avec la cle service_role (qui ignore la RLS) : aucun acces anon / authenticated.

CREATE TABLE IF NOT EXISTS public.cockpit_vision (
  date DATE PRIMARY KEY,
  contenu JSONB NOT NULL,
  cree_le TIMESTAMPTZ DEFAULT now(),
  maj TIMESTAMPTZ DEFAULT now()
);
COMMENT ON TABLE public.cockpit_vision IS 'Rapport quotidien Claude pour l onglet Vision du Cockpit (lu avec la cle service_role).';
ALTER TABLE public.cockpit_vision ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cockpit_vision FROM anon, authenticated;
