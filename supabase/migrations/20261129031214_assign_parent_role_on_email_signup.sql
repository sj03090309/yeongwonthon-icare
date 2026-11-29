create function public.assign_icare_email_account_role()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.role = 'authenticated'
    and new.is_anonymous is false
    and new.email is not null
    and new.raw_app_meta_data->>'provider' = 'email'
    and not (new.raw_app_meta_data ? 'role')
  then
    new.raw_app_meta_data := new.raw_app_meta_data || '{"role":"user"}'::jsonb;
  end if;
  return new;
end;
$$;

revoke execute on function public.assign_icare_email_account_role() from public, anon, authenticated;
grant execute on function public.assign_icare_email_account_role() to supabase_auth_admin;

-- Supabase Auth sets the authenticated role immediately after inserting a new user.
create trigger assign_icare_email_account_role
before insert or update of role on auth.users
for each row execute function public.assign_icare_email_account_role();

update auth.users
set raw_app_meta_data = raw_app_meta_data || '{"role":"user"}'::jsonb
where role = 'authenticated'
  and is_anonymous is false
  and email_confirmed_at is not null
  and raw_app_meta_data->>'provider' = 'email'
  and not (raw_app_meta_data ? 'role');
