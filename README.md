# Klicks OS

The operating system for Klicks Media: CRM, clients, deliverables, tasks, production, content calendar, creators, SOPs, time tracking, finance, owner dashboard and client portal.

## Stack

- Next.js (App Router) + Tailwind CSS, hosted on Vercel
- Supabase: Postgres, email sign-in links, row-level security

## Setup

1. Create a Supabase project. In the SQL editor, run each file in `supabase/migrations/` in order.
2. Copy `.env.example` to `.env.local` and fill in the Supabase URL and anon key.
3. `npm install` then `npm run dev`.

## First owner account

Sign-up is closed: people are invited. In Supabase, go to Authentication > Users > Invite user and invite the owner's email. Then in the SQL editor:

```sql
update profiles set role_id = (select id from roles where name = 'Owner'), full_name = 'Nafi'
where email = 'owner@klicksmedia.com';
```

## Security model

- Every login has one role. Roles are `owner`, `staff` or `client` kinds.
- Module access per role (none / view / edit) lives in `role_permissions` and is enforced by RLS.
- Staff see all clients or only assigned clients (`profiles.client_scope`).
- Client logins see only their own client (`profiles.client_id`).
- Money lives in separate tables (`client_finance`) readable only with finance access.

## Brand

Interface: Klicks orange `#DE583A`, black `#202020`, white `#F8F8F8`. Status only: green, yellow, red, always with a word.
