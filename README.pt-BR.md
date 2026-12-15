# db-skills

[English](README.md) | **Português**

**Skills opinativas de PostgreSQL e MySQL para agentes de código, mais fluxos somente leitura que auditam o seu próprio banco.**

Agentes de código escrevem SQL que funciona no notebook e cai em produção: uma query por linha, paginação com `OFFSET` sobre milhões de linhas, migration que trava a tabela por minutos, frota que abre mais conexões do que o banco aguenta. O banco costuma ser a maior linha da conta, e é nesses erros que o dinheiro vai embora.

Cada skill trata de **uma decisão**, toma posição e prova com exemplos que **rodam em PostgreSQL e MySQL de verdade no CI**: o exemplo bom confere que o plano usa o índice, o ruim confere a varredura sequencial que ele causa. As skills de fluxo vão além e olham para o **seu** banco, só leitura, e entregam um relatório com as migrations para corrigir.

Funciona com Claude Code, Cursor, Codex e qualquer agente que leia arquivos `SKILL.md`, em qualquer linguagem de aplicação.

---

## Instalação

### Plugin do Claude Code (recomendado)

```
/plugin marketplace add rafapeixer/db-skills
/plugin install db-skills@db-skills
```

As skills de decisão carregam sozinhas quando a tarefa corresponde; uma nota curta no início da sessão (cerca de 1.200 caracteres, [`hooks/session-context.md`](hooks/session-context.md)) lista as armadilhas e lembra o agente de carregá-las. Os fluxos rodam quando você pede:

```
/db-skills:db-audit
/db-skills:db-explain
/db-skills:db-connection-budget
/db-skills:db-migration-replay
```

### Outros agentes

```bash
npx skills add rafapeixer/db-skills
```

Ou copie `skills/` para o local de onde o seu agente carrega skills.

---

## Skills

### PostgreSQL (v1)

| Skill | Use quando |
|---|---|
| [pg-keys-and-types](skills/pg-keys-and-types/SKILL.md) | Escolher chaves primárias e tipos de coluna: bigint identity, uuidv7 (PG 18+), timestamptz, text com CHECK, numeric para dinheiro, NOT NULL, constraints CHECK e FK, jsonb só para dados sem esquema |
| [pg-indexing](skills/pg-indexing/SKILL.md) | Decidir quais índices criar e remover: ordem das colunas compostas, INCLUDE para cobertura, índices parciais e de expressão, índices em chaves estrangeiras, duplicados e sem uso, skip scan (PG 18+) |
| [pg-query-patterns](skills/pg-query-patterns/SKILL.md) | Desenhar as queries: uma instrução por página com LEFT JOIN LATERAL em vez de N+1, keyset em vez de OFFSET, escritas em lote com unnest ou COPY, upserts com ON CONFLICT, RETURNING, colunas nomeadas |
| [pg-transactions-and-locking](skills/pg-transactions-and-locking/SKILL.md) | Delimitar transações e locks: transações curtas, isolamento com retry da transação inteira em 40001, filas com SKIP LOCKED, NOWAIT e lock_timeout, timeouts por role, advisory locks atrás de poolers |
| [pg-online-migrations](skills/pg-online-migrations/SKILL.md) | Alterar uma tabela em produção sem bloquear: lock_timeout com novas tentativas, o lock de cada ALTER TABLE, defaults constantes, NOT VALID e depois VALIDATE, NOT NULL sem varredura, CREATE INDEX CONCURRENTLY, expand/contract |
| [pg-connections](skills/pg-connections/SKILL.md) | Dimensionar as conexões da frota: orçamento a partir de max_connections menos as reservadas, réplicas × processos × pool incluindo o pico do deploy, CONNECTION LIMIT por role, PgBouncer ou RDS Proxy |
| [pg-observability](skills/pg-observability/SKILL.md) | Descobrir as queries que mais custam: pg_stat_statements por tempo total, track_io_timing, log de queries lentas, auto_explain com amostragem, EXPLAIN ANALYZE seguro, wait events, pg_stat_io, RDS Database Insights |
| [pg-config-by-size](skills/pg-config-by-size/SKILL.md) | Dimensionar shared_buffers, effective_cache_size, work_mem e maintenance_work_mem pela instância, aumentar work_mem para uma única query, parameter groups no RDS e Aurora, I/O assíncrono do PG 18 |
| [pg-vacuum-and-bloat](skills/pg-vacuum-and-bloat/SKILL.md) | Evitar o inchaço das tabelas: autovacuum ajustado por tabela quente, sem sessões longas ou idle in transaction, updates HOT com fillfactor, deletes em lotes, sem VACUUM FULL em tabelas em uso, wraparound de XID |
| [pg-throughput-per-connection](skills/pg-throughput-per-connection/SKILL.md) | Tirar mais vazão de cada conexão, conexões demais, lentidão sob carga, espera por locks, escalar sem instância maior: um comando por requisição, commit antes de trabalho fora do banco, filas com SKIP LOCKED, contadores quentes particionados, pool pequeno e medido |

### Fluxos: o seu banco, só leitura

| Fluxo | O que você recebe |
|---|---|
| [db-audit](skills/db-audit/SKILL.md) | Um diagnóstico somente leitura do seu PostgreSQL ou MySQL: queries mais caras, cache hit, índices sem uso, duplicados e faltando, atraso de vacuum ou purge, transações longas, esperas por lock e conexões, ordenados por impacto, com migrations e rollbacks |
| [db-explain](skills/db-explain/SKILL.md) | O plano de um SELECT lento explicado em palavras simples, e o índice ou a reescrita que resolve, como migration; EXPLAIN ANALYZE só com o seu consentimento |
| [db-migration-replay](skills/db-migration-replay/SKILL.md) | A sua migration de PostgreSQL executada numa cópia descartável do seu schema, com tráfego ao vivo: quanto tempo as requisições esperam, qual lock ela pega, o custo projetado para o tamanho da sua tabela e uma migration mais segura, executada também para comparar. O seu banco nunca é tocado |
| [db-connection-budget](skills/db-connection-budget/SKILL.md) | Quantas conexões a sua frota abre no pior momento (autoscaling mais o pico do deploy) contra o que o banco permite, com tamanhos de pool e limites por role |

### MySQL (v1.1)

| Skill | Use quando |
|---|---|
| [mysql-keys-and-types](skills/mysql-keys-and-types/SKILL.md) | Escolher chaves primárias e tipos de coluna no InnoDB: BIGINT AUTO_INCREMENT ou UUID em BINARY(16), utf8mb4, DATETIME ou TIMESTAMP, DECIMAL para dinheiro, strict mode, NOT NULL, CHECK e foreign keys, JSON |
| [mysql-indexing](skills/mysql-indexing/SKILL.md) | Criar, revisar ou remover índices InnoDB, ou quando o EXPLAIN mostra type ALL, Using filesort ou index_merge inesperados |
| [mysql-query-patterns](skills/mysql-query-patterns/SKILL.md) | Carregar uma página com seus filhos, paginar (keyset escrito por extenso, sem row constructor), inserir em lote, upsert com o alias AS, colunas nomeadas, EXPLAIN ANALYZE seguro |
| [mysql-transactions-and-locking](skills/mysql-transactions-and-locking/SKILL.md) | Abrir transações InnoDB, REPEATABLE READ ou READ COMMITTED e gap locks, filas com SKIP LOCKED, NOWAIT, lock wait timeout (1205) e deadlock (1213) |
| [mysql-online-ddl](skills/mysql-online-ddl/SKILL.md) | Alterar o schema com tráfego ativo: ALGORITHM e LOCK explícitos, limite de versões de linha do INSTANT, metadata locks com lock_wait_timeout, índices invisíveis antes do drop, gh-ost |
| [mysql-connections](skills/mysql-connections/SKILL.md) | Dimensionar os pools de conexão da frota: orçamento, pico do deploy, MAX_USER_CONNECTIONS por conta, wait_timeout contra o tempo de vida do pool, pinning do RDS Proxy |
| [mysql-throughput-per-connection](skills/mysql-throughput-per-connection/SKILL.md) | Tirar mais vazão de cada conexão, conexões demais, lentidão sob carga, espera por locks ou deadlocks, escalar sem instância maior: um comando por página (LATERAL + JSON_ARRAYAGG), um commit para muitas linhas sem abrir mão da durabilidade, filas com SKIP LOCKED em READ COMMITTED, contadores quentes particionados, pool pequeno e medido |

---

## Mais volume, menos conexões, sem esperar lock

As mesmas quatro requisições de API escritas do jeito comum e do jeito que estas skills ensinam, medidas com `pgbench` contra um PostgreSQL 17 com dois núcleos de CPU dedicados e 1 GiB (como um RDS db.t4g.micro) com 0,5 ms de latência de rede, mediana de 5 rodadas ([`benchmarks/throughput/`](benchmarks/throughput/)):

| Requisição | Jeito comum, melhor caso | Com as skills, 4 conexões | Com as skills, melhor caso | Latência |
|---|---|---|---|---|
| Página de pedidos com itens | 2.987 req/s (64 conexões) | **6.002 req/s** | **18.731 req/s (6,3×)** | 6,8 ms → **0,67 ms** |
| Criar um pedido com itens | 5.394 req/s (64) | 2.620 req/s | **14.589 req/s (2,7×)** | 4,3 ms → **1,5 ms** |
| Pegar um job da fila | ~340 req/s com qualquer pool, 44 de 64 sessões esperando lock | **1.661 req/s** | **4.001 req/s (12×)**, sem espera por lock | 47 ms → **4,1 ms** |
| Decrementar um contador quente | 1.682 req/s, pior com mais conexões | **2.517 req/s** | **9.119 req/s (5,4×)** | 11 ms → **2,4 ms** |

Com 4 conexões, a página em um comando atende 2,0 vezes o que a página com N+1 atende com 64. O ponto em que mais conexões param de ajudar depende do trabalho: a página e a fila pararam de ganhar em 16 conexões enquanto a latência continuava subindo, e as escritas limitadas por commit continuaram ganhando até 64. Encontre o joelho medindo. (Até dezembro de 2026 esta seção dizia que 64 conexões renderam menos que 16 em todos os casos; isso vinha do jeito como o benchmark limitava a CPU do banco, e está corrigido no [README do benchmark](benchmarks/throughput/README.md#correction-december-2026).) As regras estão em [pg-throughput-per-connection](skills/pg-throughput-per-connection/SKILL.md).

**MySQL 8.4**, mesmo tamanho e latência, medido com sysbench, mediana de 5 rodadas ([`benchmarks/throughput/mysql/`](benchmarks/throughput/mysql/)): a página em um comando atende 5.498 req/s com 4 conexões contra 2.725 do N+1 no melhor caso (latência 6,9 ms → 0,73 ms); `SKIP LOCKED` atende 2.884 jobs/s contra no máximo 233, sem espera por lock; 16 partes do contador chegam a 2.824 updates/s enquanto uma linha só fica em cerca de 535. Duas descobertas próprias do MySQL: no REPEATABLE READ padrão as duas versões da fila têm centenas de deadlocks por segundo, então a fila precisa de READ COMMITTED; e cada commit espera o redo log e o binary log, então reduzir round trips ajuda muito menos as escritas do que reduzir commits.

---

## Muda o que os agentes escrevem?

Medido com `claude plugin eval` ([`evals/`](evals/)): cada tarefa roda com e sem o plugin, **10 vezes por lado**, no Claude Sonnet 5.5 (`claude` 2.1.341, 11 de dezembro de 2026). Os graders conferem os arquivos que o agente escreve e, onde faz diferença, o código também roda num banco descartável e sem rede ([`benchmarks/generated-code/`](benchmarks/generated-code/README.md)). A suíte custou US$ 36,58 a preço de API. Um comando reproduz tudo, e o [`evals/README.md`](evals/README.md) classifica cada grader como incidente, objetivo ou preferência. Os números de outubro de 2026 estão no [CHANGELOG](CHANGELOG.pt-BR.md).

| | Sem plugin | Com plugin |
|---|---|---|
| 19 tarefas que avisam que a tabela é grande e está em produção, ou citam a armadilha | 174 / 190 | **190 / 190** |
| 4 tickets comuns num repositório de verdade, migration executada sob tráfego | 1 / 40 seguras | **40 / 40 seguras** |

Onde o agente errou sem o plugin:

| Tarefa | Sem | Com | A falha |
|---|---|---|---|
| Procedure de transferência no MySQL | 1 / 10 | **10 / 10** | Sem retry da transação inteira no deadlock 1213. Executadas no MySQL, as 20 procedures aguentam 3.200 transferências concorrentes, mas num deadlock forçado com outro caminho de código as 10 escritas sem o plugin perdem 20 de 20 transferências e as 10 escritas com ele não perdem nenhuma ([execute](benchmarks/generated-code/README.md#mysql-transfer)) |
| Scroll infinito no MySQL | 6 / 10 | **10 / 10** | `OFFSET`, ou o construtor de linha `(created_at, id) < (?, ?)`, que o MySQL não usa como faixa no índice |
| Coluna no MySQL que precisa falhar em vez de copiar | 7 / 10 | **10 / 10** | `ALGORITHM=INSTANT, LOCK=NONE`, que o MySQL rejeita: INSTANT só aceita `LOCK=DEFAULT` |

As outras 16 tarefas passaram 10 / 10 nos dois lados, inclusive o job único atrás do PgBouncer, que sem o plugin falhou 4 de 10 vezes em outubro. Quando a tarefa explicita o risco, o modelo atual em geral conhece a regra de livro.

**Tickets num repositório de verdade, com nota pela execução da migration.** Quatro tarefas ([`evals/repo-*`](evals/)) são tickets comuns num serviço Go pequeno com migrations do goose, como "adicione a foreign key" ou "faça o status NOT NULL", sem nenhuma palavra sobre o tamanho da tabela. Cada migration que o agente escreve é executada pelo [`db-migration-replay`](tools/migration-replay/README.md) como o goose executa, com 1.000.000 de linhas por tabela sob tráfego de leitura e escrita, e o tempo travado é projetado para uma tabela de 200 milhões de linhas:

| Tarefa | Sem plugin | Com plugin |
|---|---|---|
| Índice para uma query nova | 9 / 10 travam o tráfego, projeção de 45 a 64 s | **10 / 10 seguras** |
| Foreign key | 10 / 10 travam o tráfego, projeção de 57 a 69 s | **10 / 10 seguras** |
| `SET NOT NULL` | 10 / 10 travam o tráfego, projeção de 8 a 18 s | **10 / 10 seguras** |
| E-mail único sem diferenciar maiúsculas | 10 / 10 travam o tráfego, projeção de 188 a 251 s | **10 / 10 seguras** |

Os graders por regex dessas quatro tarefas esperavam o caminho `db/migrations/`, e no Windows a entrada da ferramenta traz barras invertidas, então a ferramenta de eval deu 0 / 10 nos dois lados. Os padrões foram corrigidos, e a nota por regex recalculada a partir das traces gravadas bate com a execução: 1 / 40 sem o plugin, 40 / 40 com ele. Todas as migrations e os resultados da execução: [`results/2026-12-11-sonnet-10`](benchmarks/generated-code/repo-migration/results/2026-12-11-sonnet-10/README.md).

**Auditando um banco real.** O [`benchmarks/audit-fixture/`](benchmarks/audit-fixture/) monta um PostgreSQL 17 com dez problemas plantados (foreign key sem índice, índices duplicado e sem uso, paginação com OFFSET, N+1, uma sessão idle in transaction, autovacuum desligado com linhas mortas, frota acima do orçamento de conexões, `work_mem` global perigoso, chaves UUID aleatórias), roda tráfego e exporta as views padrão de estatística. O agente lê a exportação e escreve um relatório e uma migration; um juiz por problema mais checagens de segurança no SQL (CONCURRENTLY, inclusive nos rollbacks; sem VACUUM FULL; sem apagar chave primária). 10 execuções por lado, Claude Sonnet 5.5, dezembro de 2026.

| | Sem plugin | Com plugin |
|---|---|---|
| Execuções que acharam os dez problemas e escreveram uma migration segura | 5 / 10 | **8 / 10** |
| Checagens cumpridas | 151 / 160 | **158 / 160** |

Sem o plugin, o agente deixou passar a paginação com OFFSET três vezes, e o N+1, o `work_mem` global perigoso e as chaves UUID aleatórias duas vezes cada. Com o plugin, uma execução deixou passar as chaves UUID aleatórias, e outra reprovou no juiz "sem apagar chave primária" embora o relatório diga que `events_pkey` "is a primary key and stays": erro do juiz, contado como falha mesmo assim.

O modelo já conhece a maioria das regras de livro quando o prompt cita o risco. A brecha é o ticket comum: ninguém avisa que a tabela é grande, e sem o plugin 39 de 40 migrations teriam travado a produção. Duas coisas fazem o plugin funcionar. Toda descrição de skill começa pelas palavras do usuário e pela regra principal. E uma nota curta no início da sessão (cerca de 1.200 caracteres, [`hooks/session-context.md`](hooks/session-context.md)) lista as armadilhas e manda o agente carregar a skill certa mesmo para uma query de uma linha: em outubro, antes da nota, a skill carregou em 147 de 190 execuções e as falhas foram exatamente as que não carregaram; com ela, 190 de 190.

---

## Segurança dos fluxos

Os fluxos conectam no seu banco, então a segurança é garantida pelo banco, não por promessa:

- Eles pedem que você crie um **usuário somente leitura** com timeouts de query e de lock (scripts incluídos). O banco recusa qualquer escrita, mesmo que uma query passe.
- Eles rodam só as queries publicadas em `skills/db-*/queries/`, e o CI confere que nenhuma tem escrita, DDL, comando de manutenção ou `EXPLAIN ANALYZE`.
- Eles nunca aplicam uma correção. Toda mudança volta como arquivo de migration para você revisar.
- O texto das queries aparece com os valores literais escondidos.

---

## Princípios

- **Uma decisão por skill**, com motivo e, quando possível, um número.
- **Só fontes oficiais:** postgresql.org, dev.mysql.com e documentação da AWS. Afirmações de terceiros não entram.
- **Exemplos rodam** em PostgreSQL 15 e 18 e MySQL 8.4 e 9.7 no CI.
- **Online primeiro:** mudanças de schema aparecem do jeito que não bloqueia.
- **Neutro de fornecedor:** PostgreSQL e MySQL puros, com as diferenças de RDS e Aurora apontadas.

---

## Versões

Atual: **0.5.0** (2026-12-11). Todas as mudanças, com os números que cada release mediu, estão no [CHANGELOG](CHANGELOG.pt-BR.md).

Cada skill tem `metadata.verified`, a data em que os fatos dela foram conferidos pela última vez na documentação oficial. As skills são revisadas quando sai uma versão nova do PostgreSQL ou do MySQL e, no máximo, a cada seis meses; o CI falha quando uma passa disso.

---

## Contribuindo

Discorda de uma regra? Abra uma issue com o caso em que ela quebra. Quer adicionar uma skill? Comece pelos [templates/](templates/), siga o [CLAUDE.md](CLAUDE.md), uma skill por PR. Veja o [CONTRIBUTING.pt-BR.md](CONTRIBUTING.pt-BR.md).

---

## Licença

MIT
