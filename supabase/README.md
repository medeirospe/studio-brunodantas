# Horários do Studio Bruno Dantas

O site continua conectado ao projeto identificado em `dist/studio-db.js`. Renomear o repositório não muda o banco. Antes de usar o site com outro salão, confira a equipe, os serviços, as fotos e quem tem acesso administrativo. Se o banco já tiver dados reais de outro negócio, use uma instância separada com o esquema original e os acessos corretos.

## Ativação

1. No Supabase do salão, confira se o banco já tem a estrutura original de agendamentos. A migração usa PostgreSQL 14 ou posterior, `public.is_studio_admin()` e `public.agendamentos` com `inicio` e `fim` em `timestamptz`, `profissional_id` e `situacao`.
2. Confira se `create_appointment`, `editar_agendamento`, `busy_slots` ou outras validações antigas impõem dias ou horários fixos. O código dessas funções fica no banco. Se existirem limites fixos, adapte somente a restrição de expediente para aceitar os períodos da nova agenda. Preserve os controles de acesso, prazo, duração e conflitos entre reservas.
3. No SQL Editor, execute uma vez o arquivo [202612180001_studio_schedule.sql](migrations/202612180001_studio_schedule.sql) inteiro. A migração cria a configuração, restringe a edição aos administradores e valida o intervalo de atendimento ao gravar reservas. Nenhum agendamento existente é alterado.
4. Recarregue o site e entre em **Agenda → Configurar horários**. Confira se a pausa aparece na página inicial e no calendário do cliente em outro navegador. Em um ambiente de teste, abra uma data fora do expediente antigo, reserve às 08h e teste a remarcação.

Enquanto a tabela estiver ausente, o site exibe o expediente padrão e os feriados. A edição fica desativada. A proteção no banco só entra em vigor com a migração.

## Como a agenda escolhe os horários

- **Por data** define o expediente completo de um dia e substitui a semana, as pausas diárias e o fechamento de feriado. Use **Restaurar padrão** e salve para retirar a exceção.
- **Feriados** ficam fechados por padrão. O cálculo segue os [feriados nacionais, estaduais e municipais da Prefeitura de São Paulo](https://prefeitura.sp.gov.br/web/prefeitura-de-sao-paulo/w/prefeitura-de-s%C3%A3o-paulo-divulga-calend%C3%A1rio-de-feriados-e-pontos-facultativos-para-2026), incluindo Sexta-feira Santa e Corpus Christi. Pontos facultativos podem ser fechados por data.
- **Por semana** define os períodos recorrentes. O studio abre terça das 10h às 18h, quarta das 10h às 19h, quinta e sexta das 8h às 20h e sábado das 8h às 18h. Domingo e segunda ficam fechados por padrão.
- **Pausas diárias** desconta intervalos como o almoço de 12h30 a 13h30 dos dias regulares. **Bloquear intervalo** permite retirar uma faixa de uma data ou dia da semana.
- As alterações valem para a equipe toda. Reservas existentes permanecem na agenda. Cada nova reserva precisa caber por inteiro em um período aberto.

Para testar as regras do calendário localmente, execute `node --test tests/schedule.test.js` na raiz do projeto.
