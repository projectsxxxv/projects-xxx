# Frontend do site de evento

Este diretório é a raiz do projeto na Vercel. As páginas estáticas, o checkout compartilhado e as funções de API ficam aqui.

## Organização

- `index.html` e as páginas por rota formam o site público.
- `ingressos/` contém a interface compartilhada de compra.
- `api/events.js` lê o catálogo publicado do Supabase usando a chave publishable e as políticas RLS.
- `api/checkout.js` cria pedidos e consulta pagamentos usando a secret key somente no servidor.
- `lib/server/` reúne o acesso server-side ao Supabase e a conversão do catálogo para o formato da página.
- `guiche/` mantém a rota visual de compatibilidade e encaminha a compra ao checkout interno.
- `imagens/` contém as mídias do frontend. `imagens/originais/` guarda os arquivos-fonte e é excluída dos deploys.

O servidor para VPS fica em `../../backend/server.js` e usa SQLite. Ele serve a mesma tela e a rota `/api/events`, usando o catálogo local.
