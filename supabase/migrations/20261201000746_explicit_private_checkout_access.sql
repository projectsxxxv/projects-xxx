
create policy orders_client_access_blocked on public.orders
  for all to anon, authenticated using (false) with check (false);
create policy order_items_client_access_blocked on public.order_items
  for all to anon, authenticated using (false) with check (false);
create policy tickets_client_access_blocked on public.tickets
  for all to anon, authenticated using (false) with check (false);
revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
