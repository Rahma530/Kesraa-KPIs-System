-- ALREADY APPLIED to Production on 2026-12-30 (manually, via Supabase MCP after
-- review and explicit approval). This file records what was run, for history.
--
-- Fixes a real issue flagged by the Supabase security advisor right after
-- 202612300001_evaluations_rls_hardening.sql: rls_current_employee() and
-- rls_employee_profile() were SECURITY DEFINER functions living in the public
-- schema with EXECUTE granted to `authenticated` -- which made them directly
-- callable via PostgREST RPC (/rest/v1/rpc/rls_employee_profile), letting any
-- signed-in user look up any OTHER employee's department_id/job_title/
-- system_role directly, bypassing employees' own "own profile only" RLS. That
-- capability must exist only for use *inside* the evaluations RLS policies,
-- never as a public endpoint.
--
-- Fix: move the 4 helper functions into a schema (rls_private) that is not
-- exposed to PostgREST, so they remain fully usable from within policies
-- (ordinary SQL function resolution, unaffected by API exposure) but return
-- 404/not-found if called as a REST RPC endpoint. No authorization logic
-- changes here -- same rules, same who-sees-what, just a private home for the
-- lookup functions.

begin;

create schema if not exists rls_private;
revoke all on schema rls_private from public, anon, authenticated;
grant usage on schema rls_private to authenticated;

create or replace function rls_private.rls_current_employee()
returns table(id text, department_id text, job_title text, system_role text)
language sql
security definer
set search_path = ''
stable
as $$
  select id, department_id, job_title, system_role::text
  from public.employees
  where auth_user_id = auth.uid();
$$;
revoke all on function rls_private.rls_current_employee() from public, anon;
grant execute on function rls_private.rls_current_employee() to authenticated;

create or replace function rls_private.rls_employee_profile(p_employee_id text)
returns table(department_id text, job_title text, system_role text, is_evaluable boolean)
language sql
security definer
set search_path = ''
stable
as $$
  select
    department_id,
    job_title,
    system_role::text,
    (department_id is distinct from 'dept-mg' and system_role::text not in ('ADMIN', 'HR', 'CEO'))
  from public.employees
  where id = p_employee_id;
$$;
revoke all on function rls_private.rls_employee_profile(text) from public, anon;
grant execute on function rls_private.rls_employee_profile(text) to authenticated;

create or replace function rls_private.rls_sales_track(p_job_title text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_job_title ~* 'tele[[:space:]-]*sales' then 'TeleSales'
    when p_job_title ~* 'sales' then 'Sales'
    else null
  end;
$$;
revoke all on function rls_private.rls_sales_track(text) from public, anon;
grant execute on function rls_private.rls_sales_track(text) to authenticated;

create or replace function rls_private.rls_within_team_leader_scope(
  p_actor_department_id text,
  p_actor_job_title text,
  p_target_department_id text,
  p_target_job_title text
)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select case
    when p_target_department_id is distinct from p_actor_department_id then false
    when p_actor_department_id is distinct from 'dept-sales' then true
    when p_target_job_title ~* 'sales[[:space:]]*manager' then false
    when rls_private.rls_sales_track(p_actor_job_title) = 'Sales' then true
    else rls_private.rls_sales_track(p_actor_job_title) is not distinct from rls_private.rls_sales_track(p_target_job_title)
  end;
$$;
revoke all on function rls_private.rls_within_team_leader_scope(text, text, text, text) from public, anon;
grant execute on function rls_private.rls_within_team_leader_scope(text, text, text, text) to authenticated;

-- Rebuild the 3 evaluations policies to call the private-schema functions.
drop policy if exists evaluations_select_scoped on public.evaluations;
drop policy if exists evaluations_restrict_to_scoped_access on public.evaluations;
drop policy if exists evaluations_write_scoped on public.evaluations;

create policy evaluations_select_scoped
  on public.evaluations
  for select
  to authenticated
  using (
    (
      (
        (select system_role from rls_private.rls_current_employee()) in ('ADMIN', 'HR', 'CEO', 'HEAD_TECHNICAL')
        or (auth.jwt() -> 'app_metadata' -> 'additional_permissions') ? 'ADMIN'
      )
      and (
        (auth.jwt() -> 'app_metadata' -> 'additional_permission_scope') is null
        or (select department_id from rls_private.rls_employee_profile(employee_id)) in (
          select jsonb_array_elements_text(
            auth.jwt() -> 'app_metadata' -> 'additional_permission_scope' -> 'departmentIds'
          )
        )
      )
    )
    or (
      (select system_role from rls_private.rls_current_employee()) = 'TEAM_LEADER'
      and employee_id <> (select id from rls_private.rls_current_employee())
      and rls_private.rls_within_team_leader_scope(
        (select department_id from rls_private.rls_current_employee()),
        (select job_title from rls_private.rls_current_employee()),
        (select department_id from rls_private.rls_employee_profile(employee_id)),
        (select job_title from rls_private.rls_employee_profile(employee_id))
      )
    )
  );

create policy evaluations_restrict_to_scoped_access
  on public.evaluations
  as restrictive
  for select
  to authenticated
  using (
    (
      (
        (select system_role from rls_private.rls_current_employee()) in ('ADMIN', 'HR', 'CEO', 'HEAD_TECHNICAL')
        or (auth.jwt() -> 'app_metadata' -> 'additional_permissions') ? 'ADMIN'
      )
      and (
        (auth.jwt() -> 'app_metadata' -> 'additional_permission_scope') is null
        or (select department_id from rls_private.rls_employee_profile(employee_id)) in (
          select jsonb_array_elements_text(
            auth.jwt() -> 'app_metadata' -> 'additional_permission_scope' -> 'departmentIds'
          )
        )
      )
    )
    or (
      (select system_role from rls_private.rls_current_employee()) = 'TEAM_LEADER'
      and employee_id <> (select id from rls_private.rls_current_employee())
      and rls_private.rls_within_team_leader_scope(
        (select department_id from rls_private.rls_current_employee()),
        (select job_title from rls_private.rls_current_employee()),
        (select department_id from rls_private.rls_employee_profile(employee_id)),
        (select job_title from rls_private.rls_employee_profile(employee_id))
      )
    )
  );

create policy evaluations_write_scoped
  on public.evaluations
  for all
  to authenticated
  using (
    employee_id <> (select id from rls_private.rls_current_employee())
    and coalesce((select is_evaluable from rls_private.rls_employee_profile(employee_id)), false)
    and (
      (
        (
          (select system_role from rls_private.rls_current_employee()) in ('ADMIN', 'HR', 'CEO', 'HEAD_TECHNICAL')
          or (auth.jwt() -> 'app_metadata' -> 'additional_permissions') ? 'ADMIN'
        )
        and (
          (auth.jwt() -> 'app_metadata' -> 'additional_permission_scope') is null
          or (select department_id from rls_private.rls_employee_profile(employee_id)) in (
            select jsonb_array_elements_text(
              auth.jwt() -> 'app_metadata' -> 'additional_permission_scope' -> 'departmentIds'
            )
          )
        )
      )
      or (
        (select system_role from rls_private.rls_current_employee()) = 'TEAM_LEADER'
        and rls_private.rls_within_team_leader_scope(
          (select department_id from rls_private.rls_current_employee()),
          (select job_title from rls_private.rls_current_employee()),
          (select department_id from rls_private.rls_employee_profile(employee_id)),
          (select job_title from rls_private.rls_employee_profile(employee_id))
        )
      )
    )
  )
  with check (
    employee_id <> (select id from rls_private.rls_current_employee())
    and coalesce((select is_evaluable from rls_private.rls_employee_profile(employee_id)), false)
    and (
      (
        (
          (select system_role from rls_private.rls_current_employee()) in ('ADMIN', 'HR', 'CEO', 'HEAD_TECHNICAL')
          or (auth.jwt() -> 'app_metadata' -> 'additional_permissions') ? 'ADMIN'
        )
        and (
          (auth.jwt() -> 'app_metadata' -> 'additional_permission_scope') is null
          or (select department_id from rls_private.rls_employee_profile(employee_id)) in (
            select jsonb_array_elements_text(
              auth.jwt() -> 'app_metadata' -> 'additional_permission_scope' -> 'departmentIds'
            )
          )
        )
      )
      or (
        (select system_role from rls_private.rls_current_employee()) = 'TEAM_LEADER'
        and rls_private.rls_within_team_leader_scope(
          (select department_id from rls_private.rls_current_employee()),
          (select job_title from rls_private.rls_current_employee()),
          (select department_id from rls_private.rls_employee_profile(employee_id)),
          (select job_title from rls_private.rls_employee_profile(employee_id))
        )
      )
    )
  );

-- Remove the old public-schema versions now that nothing references them.
drop function if exists public.rls_within_team_leader_scope(text, text, text, text);
drop function if exists public.rls_sales_track(text);
drop function if exists public.rls_employee_profile(text);
drop function if exists public.rls_current_employee();

commit;
