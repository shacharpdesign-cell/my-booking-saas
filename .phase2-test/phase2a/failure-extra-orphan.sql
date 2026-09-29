-- Negative fixture: only the explicitly transformed orphan target may be removed.
INSERT INTO public.profiles (id, business_name, slug, address, weekly_hours)
VALUES ('a2000000-0000-4000-8000-000000000004', 'SYNTHETIC EXTRA ORPHAN',
        'p2a-extra-orphan', 'TEST ADDRESS', '{}');