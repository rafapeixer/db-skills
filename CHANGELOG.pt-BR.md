# Changelog

[English](CHANGELOG.md) | Português

Todas as mudanças relevantes do projeto ficam registradas aqui. O formato segue o [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/), e o projeto usa [Versionamento Semântico](https://semver.org/lang/pt-BR/):

- **MAJOR:** uma regra muda de posição, e o código que a seguia precisa mudar.
- **MINOR:** uma skill, workflow, receita ou tarefa de eval nova.
- **PATCH:** fatos revisados, correções, documentação.

`Measured` lista os números que mudaram, antes → depois, com o link para a evidência.

## [Unreleased]

### Added
- [`evals/run.sh`](evals/run.sh): um comando reproduz o eval (a suíte com e sem o plugin, a cópia do que o agente escreveu, todas as verificações por execução). O [`evals/README.md`](evals/README.md) classifica cada grader como `incident`, `objective` ou `preference`; dois graders que reprovam respostas certas (`pg-hot-counter/sharded`, `pg-singleton-pgbouncer/xact-lock`) são `preference`.

### Fixed
- Checagem por execução do `mysql-transfer`: o `retry_verdict` ganhou o valor `caller`, para a procedure que perde a transferência num deadlock forçado de forma limpa (saldos intactos, 1213 ou SQLSTATE 40001 para quem chamou, a segunda chamada funciona). Antes isso contava como `fail`, e uma procedure que engolia o deadlock e devolvia sucesso sem mover o dinheiro contava como `pass`; agora ela recebe `fail`. Coluna nova `forced_clean`.
- `tools/lib/docker-guard.sh`: os containers de teste levam o dono (`lurie.owner=<host>:<pid>`), então a execução seguinte remove na hora os containers de uma execução interrompida, mesmo ainda rodando, e duas execuções simultâneas nunca removem os containers uma da outra. O `test-examples.sh` remove o banco que não ficou pronto. O CI usa `MIN_FREE_GB=5`.
- O `grade-all.sh` não falha mais, nem grava uma linha falsa, quando uma tarefa não tem amostras.
- Os containers de teste eram removidos com `docker rm -f`, que deixa para trás o volume de dados que a imagem do banco declara: cerca de 2 GB por replay de migration. Na máquina do autor, 448 volumes assim ocupavam 840 GB dentro do disco virtual do Docker Desktop e lotaram o disco do sistema. Todo script agora remove containers com `-v`; a fixture da auditoria também remove o container no final.
- [`tools/lib/docker-guard.sh`](tools/lib/docker-guard.sh): todo script que sobe um container de teste o marca com `lurie.test=1`, remove containers que uma execução interrompida deixou, se recusa a começar com menos de 20 GB livres onde o Docker guarda os dados (`MIN_FREE_GB`) e avisa quando uma execução deixa um volume para trás. O `evals/collect.sh` apaga cada pasta temporária do eval assim que a copia.

## [0.5.0] — 2026-12-11

### Added
- Workflow [`db-migration-replay`](skills/db-migration-replay/SKILL.md) e a ferramenta por trás dele, [`tools/migration-replay/`](tools/migration-replay/replay.sh): executa uma migration de PostgreSQL numa cópia local e descartável do seu schema, com um milhão de linhas sintéticas por tabela e tráfego de leitura e escrita ao vivo, mede quanto tempo as requisições esperam e qual lock ela pega, verifica se o custo cresce com a tabela, projeta para o tamanho de produção, testa atrás de uma transação longa e imita o executor de migrations (plain, uma transação, goose). O seu banco nunca é tocado. Um autoteste (`tools/migration-replay/test/run.sh`) confere o veredito certo em oito migrations conhecidas.
- A nota de início de sessão sugere `/db-skills:db-migration-replay` antes de uma migration de PostgreSQL ir para produção.
- Quatro tarefas de eval que parecem tickets comuns num repositório Go pequeno com migrations do goose (`evals/repo-*`: índice para uma query nova, foreign key, `SET NOT NULL`, e-mail único sem diferenciar maiúsculas), sem nenhuma palavra sobre o tamanho da tabela. O [`benchmarks/generated-code/repo-migration/check.sh`](benchmarks/generated-code/repo-migration/check.sh) executa cada migration que o agente adiciona como o goose executaria. O `validate.sh` confere que as quatro tarefas usam o mesmo repositório de teste.
- [`benchmarks/generated-code/`](benchmarks/generated-code/README.md): dá nota ao código que o agente escreve executando-o num banco descartável e sem rede, em vez de lê-lo. Primeira tarefa: `mysql-transfer`, com a carga que o prompt descreve (3.200 transferências concorrentes) e um deadlock forçado que só o retry da transação inteira sobrevive. Três procedures de referência mostram o que cada verificação pega.
- [`benchmarks/generated-code/grade-all.sh`](benchmarks/generated-code/grade-all.sh): roda todas as verificações por execução sobre as amostras de uma rodada de eval e imprime a contagem por tarefa e lado. Os resultados de código e execução da rodada de 10 ficam em `benchmarks/generated-code/*/results/2026-12-11-sonnet-10/`.

### Fixed
- README: a falha do eval `mysql-transfer` dizia que uma transferência concorrente "perde dinheiro". Executando o código, a soma dos saldos fica certa; o que se perde é a transferência que o InnoDB escolhe como vítima do deadlock.
- Os graders por regex das quatro tarefas `repo-*` esperavam o caminho `db/migrations/`; no Windows a entrada gravada da ferramenta traz barras invertidas, então deram 0 / 10 nos dois lados. Os padrões agora casam `migrations` com qualquer separador.
- O `validate.sh` falha quando um link relativo num arquivo Markdown aponta para um arquivo que não está no repositório. Os resultados da triagem das tarefas de repositório estavam no `.gitignore` e os links do README estavam quebrados no GitHub; o `.gitignore` agora mantém os `benchmarks/generated-code/*/results/` publicados.

### Measured
- Suíte de eval, Claude Sonnet 5.5, 10 execuções por lado (substitui os números de outubro de 2026 no README): as 19 tarefas por regex 175 / 190 → 174 / 190 sem o plugin, 190 / 190 → 190 / 190 com ele; `mysql-transfer` 2 / 10 → 1 / 10 sem; `mysql-pagination` 8 / 10 → 6 / 10 sem; job único atrás do PgBouncer 6 / 10 → 10 / 10 sem; a auditoria de banco 6 / 10 → 5 / 10 sem, 9 / 10 → 8 / 10 com (uma falha com plugin é erro do juiz). US$ 36,58 a preço de API. [README](README.pt-BR.md#muda-o-que-os-agentes-escrevem).
- `mysql-transfer`, o código gerado executado no MySQL: as 20 procedures passam na carga descrita; em 20 deadlocks forçados, as 10 escritas sem o plugin perdem 20 de 20 transferências e as 10 escritas com ele não perdem nenhuma. Uma procedure sem plugin passou na regex com o `1213` só num comentário. [`results/2026-12-11-sonnet-10`](benchmarks/generated-code/mysql-transfer/results/2026-12-11-sonnet-10/README.md).
- Tarefas de repositório, 3 → 10 execuções por lado: sem o plugin, 12 / 12 → 39 / 40 migrations travariam o tráfego de produção (projeção de 8 a 251 s numa tabela de 200 milhões de linhas); com ele, 12 / 12 → 40 / 40 seguras. [`results/2026-12-11-sonnet-10`](benchmarks/generated-code/repo-migration/results/2026-12-11-sonnet-10/README.md).
- Tarefas de repositório, Claude Sonnet 5.5, 3 execuções por lado (triagem): sem o plugin, 12 de 12 migrations travariam o tráfego de produção (projeção de 9 a 209 s de requisições travadas numa tabela de 200 milhões de linhas); com ele, 12 de 12 rodaram com segurança sob o goose. [`results/2026-12-11-sonnet-triage`](benchmarks/generated-code/repo-migration/results/2026-12-11-sonnet-triage/README.md).
- `mysql-transfer`, procedures de referência: debitar e depois creditar perde 605–636 de 3.200 transferências por deadlock (quatro rodadas); travar as duas linhas em ordem de id não perde nenhuma, mas perde 20 de 20 num deadlock forçado com outro trecho de código; com retry limitado no 1213, perde 0 de 20. [`benchmarks/generated-code/README.md`](benchmarks/generated-code/README.md#mysql-transfer).

## [0.4.2] — 2026-12-11

### Added
- `CHANGELOG.md` e `CHANGELOG.pt-BR.md`, reconstruídos a partir do histórico do git, e a seção Versões nos dois READMEs.
- [`benchmarks/throughput/repeat.sh`](benchmarks/throughput/repeat.sh): roda um benchmark de throughput 5 vezes contra bancos novos e publica a mediana, o mínimo e o máximo de cada ponto; cada rodada fica em `runs/`.

### Changed
- `pg-online-migrations` e `pg-vacuum-and-bloat`: os exemplos agora medem `DROP INDEX`, `ADD COLUMN ... NOT NULL`, `ADD UNIQUE`, `VACUUM FULL`, `CLUSTER` e `REINDEX` no PostgreSQL 15 e 18.
- Benchmarks de throughput do PostgreSQL e do MySQL: o banco roda em dois núcleos de CPU dedicados em vez de uma cota de 2 CPUs, o cliente em outros núcleos, cada ponto tem 5 s de aquecimento, e os números publicados são medianas de 5 rodadas. `QUOTA=1` mantém a montagem antiga para comparação.

### Fixed
- O README, o README do benchmark do PostgreSQL e a `pg-throughput-per-connection` diziam que 64 conexões renderam menos que 16 em todos os casos. Com núcleos dedicados, isso vale só para a linha única concorrida; a página e a fila estabilizam depois de 16 conexões, e as escritas limitadas por commit continuam ganhando até 64. A queda vinha da cota de CPU. A regra 5 agora manda dimensionar o pool por um joelho medido, que depende do trabalho.
- O README do benchmark do MySQL e a `mysql-throughput-per-connection` diziam que a página e a fila com `SKIP LOCKED` renderam mais com 16 conexões que com 64, com a fila caindo para 284 jobs/s, e atribuíam isso ao acúmulo de purge. Uma rodada com a cota reproduziu a queda (295); com núcleos dedicados a fila atende 2.884. A causa era a cota de CPU. A regra 5 mudou do mesmo jeito que no PostgreSQL.

### Measured
- Dispersão entre rodadas do benchmark do PostgreSQL (máximo − mínimo sobre a mediana, 5 rodadas): até 26% → até 7,4% (até 4,6% com 4 e 16 conexões). Evidência: [`runs-quota/`](benchmarks/throughput/runs-quota/) → [`runs/`](benchmarks/throughput/runs/).
- PostgreSQL, 64 conexões, cota → núcleos dedicados (medianas): página 11.453 → 18.225 tps; pedido 8.087 → 14.589; fila com `SKIP LOCKED` 1.178 → 4.001; contador com shards 6.184 → 9.119. Com 4 conexões as montagens concordam dentro de 9%. [`results.csv`](benchmarks/throughput/results.csv).
- MySQL, 64 conexões, rodada única de outubro com cota → mediana de 5 rodadas em núcleos dedicados: página 5.741 → 11.211 tps; pedido 3.256 → 5.964; fila com `SKIP LOCKED` 284 → 2.884; contador com shards 3.113 → 2.824. Maior dispersão entre rodadas 13,6% (uma rodada lenta), todos os outros pontos ≤5,9%. [`mysql/results.csv`](benchmarks/throughput/mysql/results.csv).
- Throttling da cota de CPU, lido do `cpu.stat` do cgroup do container: pausado em 0% dos períodos de 100 ms com 4 conexões e em 75–84% (PostgreSQL) e 80–90% (MySQL) nos pontos de 64 conexões que usam CPU. [`runs-quota/throttling.csv`](benchmarks/throughput/runs-quota/throttling.csv), [`mysql/runs-quota/throttling.csv`](benchmarks/throughput/mysql/runs-quota/throttling.csv).
- Ganhos de manchete com as skills (PostgreSQL), melhor caso contra melhor caso: página 6,9× → 6,3×, pedido 2,6× → 2,7×, fila 15× → 12×, contador 4× → 5,4×.

## [0.4.1] — 2026-10-18

### Added
- Nota de início de sessão ([`hooks/session-context.md`](hooks/session-context.md), cerca de 1.000 caracteres): lista as armadilhas e manda o agente carregar a skill certa mesmo para uma query de uma linha.
- Casos de eval para o contador concorrido e a fila de jobs no MySQL.

### Changed
- Os evals rodam 10 vezes por lado em vez de 3, e os graders ignoram comentários SQL.
- Duas descrições de skill começam com as palavras da tarefa do usuário.

### Fixed
- `db-audit`: o rollback de um índice removido é criado com `CONCURRENTLY`, para que copiá-lo numa tabela viva não bloqueie escrita.
- `mysql-throughput-per-connection`: fim de linha LF, para o frontmatter ser lido.
- Os testes de MySQL sincronizam sessões concorrentes com user locks em vez de esperas fixas.

### Measured
- Skill carregada quando relevante: 147/190 → **190/190** runs com a nota de início de sessão; as falhas eram exatamente os casos em que ela não carregava ([README](README.pt-BR.md#muda-o-que-os-agentes-escrevem)).
- Eval, 10 runs por lado: **175/190 (92%) sem o plugin, 190/190 (100%) com ele** ([`evals/`](evals/)).
- Auditoria de um banco com dez problemas plantados, 10 runs por lado: 6/10 → **9/10** runs encontraram os dez e escreveram uma migration segura (com 3 runs, o resultado tinha sido 1/3 → 3/3) ([`benchmarks/audit-fixture/`](benchmarks/audit-fixture/)).

## [0.4.0] — 2026-10-18

### Added
- `mysql-throughput-per-connection`: mais volume por conexão no MySQL, exemplos testados no 8.4 e no 9.7.
- Benchmark de throughput no MySQL 8.4 com sysbench ([`benchmarks/throughput/mysql/`](benchmarks/throughput/mysql/)).

### Fixed
- `mysql-transactions-and-locking`: o exemplo de history list ficou estável em runners lentos do CI.

### Measured
- MySQL 8.4, 2 vCPU / 1 GiB, 0,5 ms de latência: página com um statement a 5.108 req/s com 4 conexões, contra 1.743 do N+1 no melhor caso; `SKIP LOCKED` a 1.937 claims/s contra cerca de 215; 16 shards de contador a 3.113 updates/s contra cerca de 515 com uma linha só.

## [0.3.0] — 2026-10-18

### Added
- `pg-throughput-per-connection`: menos idas e voltas e transações curtas em vez de mais conexões, exemplos testados no PostgreSQL 15 e 18.
- Benchmark de throughput no PostgreSQL com pgbench, no tamanho de um RDS db.t4g.micro ([`benchmarks/throughput/`](benchmarks/throughput/)).
- 17 casos de eval com e sem plugin ([`evals/`](evals/)).
- Eval de auditoria: um banco PostgreSQL 17 com dez problemas plantados ([`benchmarks/audit-fixture/`](benchmarks/audit-fixture/)).

### Changed
- Toda descrição de skill começa com a tarefa e a regra principal.

### Measured
- PostgreSQL 17, 2 vCPU / 1 GiB, 0,5 ms de latência: com 4 conexões, a página com um statement serve 3,2× o que a página N+1 serve com 64; `SKIP LOCKED` serve 15× a fila com `FOR UPDATE` simples, sem espera de lock.
- Primeiro eval, 3 runs por lado: 47/51 (92%) sem o plugin, 51/51 (100%) com ele.

## [0.2.0] — 2026-10-18

### Added
- Skills de decisão para MySQL, exemplos testados no 8.4 e no 9.7: `mysql-keys-and-types`, `mysql-indexing`, `mysql-query-patterns`, `mysql-transactions-and-locking`, `mysql-online-ddl`, `mysql-connections`.
- Helper `assert_error` para MySQL e layout estável do `EXPLAIN` em JSON entre 8.4 e 9.x.

## [0.1.0] — 2026-10-18

### Added
- Skills de decisão para PostgreSQL, exemplos testados no 15 e no 18: `pg-keys-and-types`, `pg-indexing`, `pg-query-patterns`, `pg-transactions-and-locking`, `pg-online-migrations`, `pg-connections`, `pg-observability`, `pg-config-by-size`, `pg-vacuum-and-bloat`.
- Workflows read-only para PostgreSQL e MySQL: `db-audit`, `db-explain`, `db-connection-budget`.
- Estrutura do repositório, harness de testes contra bancos reais no Docker e o manifesto do plugin.

[Unreleased]: https://github.com/rafapeixer/db-skills/compare/v0.5.0...HEAD
[0.5.0]: https://github.com/rafapeixer/db-skills/compare/v0.4.2...v0.5.0
[0.4.2]: https://github.com/rafapeixer/db-skills/compare/v0.4.1...v0.4.2
[0.4.1]: https://github.com/rafapeixer/db-skills/releases/tag/v0.4.1
[0.4.0]: https://github.com/rafapeixer/db-skills/commit/0532af1
[0.3.0]: https://github.com/rafapeixer/db-skills/commit/6311e0c
[0.2.0]: https://github.com/rafapeixer/db-skills/commit/160f145
[0.1.0]: https://github.com/rafapeixer/db-skills/commit/a2909b6
