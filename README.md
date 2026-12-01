# Site de evento

Projeto único com página de eventos, checkout próprio, API de pedidos e integração PixVault. O checkout é reutilizável: cada evento fornece seus setores, ingressos, preços e regras ao mesmo fluxo.

- Na Vercel, o catálogo, pedidos e ingressos usam Supabase.
- Em execução local ou VPS, o servidor Node mantém SQLite, conforme o modo de instalação atual.
- O frontend acessa somente as rotas do próprio projeto. A chave secreta do Supabase e as credenciais do PixVault ficam no servidor.

## Estrutura

```text
backend/server.js                 API Node com SQLite para VPS e desenvolvimento
browser/site/                     Frontend e raiz configurada na Vercel
browser/site/api/                 Rotas Vercel para eventos, checkout e saúde
browser/site/lib/server/          Acesso server-side ao Supabase e montagem do catálogo
browser/site/ingressos/           Página compartilhada de compra de ingressos
browser/site/ingressos/eventos.json Catálogo usado pelo servidor SQLite
supabase/migrations/              Schema, políticas, funções e carga inicial do Supabase
Dockerfile e compose.yaml         Execução do servidor SQLite em contêiner
```

O caminho `browser/site` permanece porque é a raiz já configurada na Vercel. A pasta `imagens/originais` guarda materiais-fonte; as páginas usam as cópias otimizadas do frontend.

## Vercel e Supabase

O projeto Vercel usa `browser/site` como diretório raiz. A compra fica em `/ingressos/?evento=<slug>` e usa:

- `GET /api/events` para carregar eventos publicados e os ingressos ativos do Supabase.
- `POST /api/checkout` para validar preços, criar o pedido e solicitar a cobrança Pix.
- `GET /api/checkout?orderId=...` para consultar o pagamento e entregar os ingressos após confirmar o valor.

O projeto Supabase conectado é **GreenValey** (`xbwiqyuqzaqeoccdekfu`). A migração criou as tabelas `events`, `event_sections`, `ticket_types`, `event_checkout_settings`, `orders`, `order_items` e `tickets`. Os dois eventos atuais, dez setores e vinte tipos de ingresso foram carregados do catálogo que já estava no projeto.

O banco mantém o catálogo público separado de pedidos e dados do comprador. Todas as tabelas têm RLS; clientes sem autenticação podem ler somente dados publicados do catálogo, enquanto pedidos, compradores e ingressos ficam restritos ao backend. O backend recalcula preços e descontos no banco, e a confirmação de pagamento e a emissão dos ingressos acontecem em uma função transacional e idempotente. O CPF é enviado ao PixVault para a cobrança e não é persistido no banco.

Configure as variáveis protegidas no projeto Vercel:

1. `SUPABASE_URL`: `https://xbwiqyuqzaqeoccdekfu.supabase.co`.
2. `SUPABASE_SECRET_KEY`: crie uma secret key em **Supabase → Settings → API Keys**. A chave fica apenas no ambiente servidor. Para instalações legadas, o backend também aceita `SUPABASE_SERVICE_ROLE_KEY`.
3. `PIXVAULT_TOKEN` e `PIXVAULT_CLIENT_ID`.
4. `PIXVAULT_API_URL` e, se a conta usar outra rota de consulta de transação, `PIXVAULT_STATUS_URL`.

O URL e a chave publishable são públicos e já estão configurados para leitura do catálogo sob RLS. O endpoint `/api/health` informa se a secret key do Supabase e as variáveis do PixVault estão presentes; isso não confirma uma cobrança real nem a conexão de pagamento. A produção só fica pronta para checkout quando as chaves protegidas do Supabase e do PixVault estiverem definidas.

As migrações versionadas estão em `supabase/migrations/`. O catálogo Vercel agora vem do banco. Para alterar um evento em produção, atualize os registros no Supabase e publique uma nova migração quando a mudança for estrutural.

## Execução local ou em VPS

O servidor independente usa SQLite em `.data/orders.sqlite` e carrega o catálogo de `browser/site/ingressos/eventos.json`:

```powershell
npm start
```

Abra `http://localhost:3000`. Requer Node.js 22.13 ou mais recente.

Na VPS, use Docker Engine com Docker Compose:

```bash
cp .env.example .env
nano .env
docker compose up -d --build
docker compose ps
curl http://127.0.0.1:3000/api/health
```

O volume `orders-data` guarda o SQLite fora do container. Não use `docker compose down -v`, pois esse comando apaga o banco. Configure domínio e HTTPS no proxy reverso da VPS antes de abrir o site ao público.

## Checkout e pagamentos

A tela e as regras de checkout são compartilhadas entre eventos. O Pix é criado no PixVault; nenhum ingresso é emitido antes da confirmação do pagamento e da conferência do valor total. A mesma solicitação de status não duplica ingressos.

Não faça cobranças reais com dados de teste sem confirmar antes que a conta PixVault está em homologação.
