alter table public.salao
  add column agenda_desde time,
  add column agenda_ate time;

alter table public.salao add constraint salao_horas_da_agenda check (
  (agenda_desde is null and agenda_ate is null)
  or (
    agenda_desde is not null and agenda_ate is not null
    and agenda_desde < agenda_ate
    and extract(minute from agenda_desde) in (0, 30) and extract(second from agenda_desde) = 0
    and extract(minute from agenda_ate) in (0, 30) and extract(second from agenda_ate) = 0
  )
);

grant update (agenda_desde, agenda_ate) on public.salao to authenticated;
