create extension if not exists pgcrypto;
create table if not exists public.service_applications (
 id uuid primary key default gen_random_uuid(),
 application_no text not null unique,
 user_id uuid not null references auth.users(id) on delete cascade,
 service_type text not null check (service_type in ('bill-payment','digilocker','print-service','ippb-registration')),
 form_data jsonb not null default '{}'::jsonb,
 document_paths jsonb not null default '[]'::jsonb,
 status text not null default 'submitted' check (status in ('submitted','under_review','approved','rejected','completed')),
 payment_status text not null default 'pending' check (payment_status in ('pending','paid','failed','refunded')),
 payment_amount numeric(10,2), admin_note text,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists service_applications_user_created_idx on public.service_applications(user_id,created_at desc);
alter table public.service_applications enable row level security;
drop policy if exists "Users read own applications" on public.service_applications;
create policy "Users read own applications" on public.service_applications for select to authenticated using (auth.uid()=user_id);
drop policy if exists "Users create own applications" on public.service_applications;
create policy "Users create own applications" on public.service_applications for insert to authenticated with check (auth.uid()=user_id);
drop policy if exists "Admin read all applications" on public.service_applications;
create policy "Admin read all applications" on public.service_applications for select to authenticated using (auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid);
drop policy if exists "Admin update applications" on public.service_applications;
create policy "Admin update applications" on public.service_applications for update to authenticated using (auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid) with check (auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid);
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values ('application-documents','application-documents',false,10485760,array['image/jpeg','image/png','application/pdf']) on conflict (id) do update set public=false,file_size_limit=10485760,allowed_mime_types=array['image/jpeg','image/png','application/pdf'];
drop policy if exists "Users upload own application documents" on storage.objects;
create policy "Users upload own application documents" on storage.objects for insert to authenticated with check (bucket_id='application-documents' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists "Users read own application documents" on storage.objects;
create policy "Users read own application documents" on storage.objects for select to authenticated using (bucket_id='application-documents' and ((storage.foldername(name))[1]=auth.uid()::text or auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid));
drop policy if exists "Admin delete application documents" on storage.objects;
create policy "Admin delete application documents" on storage.objects for delete to authenticated using (bucket_id='application-documents' and auth.uid()='a29e27b7-1007-4c4e-bddc-2640558561c7'::uuid);
insert into public.portal_services(name,icon,description,form_url,sort_order,enabled)
select v.name,v.icon,v.description,'',v.sort_order,true
from (values
 ('Bill Payment','💡','बिजली, पानी, मोबाइल और DTH बिल सहायता',40),
 ('DigiLocker','🪪','DigiLocker दस्तावेज़ सहायता',41),
 ('Print Service','🖨️','PDF और फोटो प्रिंट अनुरोध',42),
 ('IPPB BC Registration','🏦','IPPB BC आवेदन सहायता',43)
) as v(name,icon,description,sort_order)
where not exists (select 1 from public.portal_services p where lower(p.name)=lower(v.name));
