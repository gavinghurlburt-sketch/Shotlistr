-- creatrr "Report a problem" (applied Dec 29, 2026 as migration creatrr_problem_reports).
-- Anyone using the app can send a report through submit_problem_report(); nobody can read, change or
-- delete reports from the app (no table policies, no table grants). The owner reads them with the
-- service role and sets seen_at once handled.
create table public.creatrr_problem_reports (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  user_id uuid references auth.users(id) on delete cascade,
  device_id text not null check (char_length(device_id) between 8 and 64),
  message text not null check (char_length(btrim(message)) between 1 and 4000),
  app_version text check (char_length(app_version) <= 40),
  ios_version text check (char_length(ios_version) <= 40),
  recent_error text check (char_length(recent_error) <= 1000),
  screenshot_jpeg_base64 text check (screenshot_jpeg_base64 is null or (char_length(screenshot_jpeg_base64) <= 1500000 and screenshot_jpeg_base64 like '/9j/%')),
  seen_at timestamptz
);
create index creatrr_problem_reports_device_recent on public.creatrr_problem_reports (device_id, created_at desc);
create index creatrr_problem_reports_unseen on public.creatrr_problem_reports (created_at) where seen_at is null;
alter table public.creatrr_problem_reports enable row level security;
revoke all on table public.creatrr_problem_reports from anon, authenticated;

create or replace function public.submit_problem_report(
  p_device_id text, p_message text, p_app_version text default null, p_ios_version text default null,
  p_recent_error text default null, p_screenshot text default null
) returns uuid language plpgsql security definer set search_path = '' as $$
declare new_id uuid;
begin
  if p_device_id is null or char_length(p_device_id) < 8 or char_length(p_device_id) > 64 then raise exception 'bad device id'; end if;
  -- at most 5 reports an hour from one phone, and 200 an hour in all
  if (select count(*) from public.creatrr_problem_reports where device_id = p_device_id and created_at > now() - interval '1 hour') >= 5 then
    raise exception 'too many reports' using errcode = 'P0001', hint = 'rate_limited'; end if;
  if (select count(*) from public.creatrr_problem_reports where created_at > now() - interval '1 hour') >= 200 then
    raise exception 'too many reports' using errcode = 'P0001', hint = 'rate_limited'; end if;
  insert into public.creatrr_problem_reports (user_id, device_id, message, app_version, ios_version, recent_error, screenshot_jpeg_base64)
  values (auth.uid(), p_device_id, btrim(p_message), left(p_app_version, 40), left(p_ios_version, 40), left(p_recent_error, 1000), nullif(p_screenshot, ''))
  returning id into new_id;
  return new_id;
end; $$;
revoke all on function public.submit_problem_report(text, text, text, text, text, text) from public;
grant execute on function public.submit_problem_report(text, text, text, text, text, text) to anon, authenticated;
