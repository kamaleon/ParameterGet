# AGENTS.md

## Objetivo do projeto

Este repositório mantém o utilitário `aws-env`, um binário Go usado para buscar parâmetros no AWS Systems Manager Parameter Store e imprimir variáveis de ambiente para serem carregadas por aplicações, especialmente dentro de imagens Docker.

O uso principal atual é embarcar os binários gerados em imagens Docker internas e executar o utilitário no startup da aplicação para exportar variáveis de ambiente a partir de um caminho configurado em `AWS_ENV_PATH`.

O README não existe no `HEAD` atual, mas o histórico do repositório contém uma versão anterior removida no commit `2a84a92`. Essa documentação descreve o projeto como uma forma segura de passar configurações e segredos para aplicações em containers usando AWS Parameter Store.

## Como funciona

- O entrypoint está em `aws-env.go`.
- Se `AWS_ENV_PATH` não estiver definido, o programa apenas registra uma mensagem e finaliza. Isso permite rodar containers localmente sem buscar parâmetros na AWS.
- Quando `AWS_ENV_PATH` existe, o programa cria uma sessão AWS usando a cadeia padrão de credenciais do SDK Go e chama `ssm.GetParametersByPath`.
- Os parâmetros são buscados com `WithDecryption=true`, portanto valores `SecureString` são descriptografados quando a role/credencial tem permissão.
- A paginação de `GetParametersByPath` é tratada recursivamente via `NextToken`.
- Por padrão, o nome da variável vem do sufixo do parâmetro depois de `AWS_ENV_PATH`; barras internas são convertidas em `_`.

Exemplo conceitual:

```sh
AWS_ENV_PATH=/prod/my-app/ AWS_REGION=us-east-1 ./aws-env
```

Pode produzir:

```sh
export DB_USERNAME=$'user'
export DB_PASSWORD=$'secret'
```

Em containers, o padrão de uso esperado é:

```sh
eval $(aws-env) && ./start-application
```

Para shells baseados em `/bin/sh`, tenha cuidado: o formato `export FOO=$'bar'` depende de comportamento compatível com Bash. O README histórico recomendava executar via `/bin/bash -c`.

## Flags e formatos

Flags atuais:

- `--recursive`: busca parâmetros abaixo do caminho de forma recursiva.
- `--format=exports`: formato padrão, imprime linhas `export`.
- `--format=dotenv`: imprime linhas compatíveis com arquivo `.env`.
- `--formatInput=parameter`: formato padrão, cada parâmetro vira uma variável.
- `--formatInput=json`: interpreta o valor do parâmetro como JSON e exporta cada chave do objeto como variável.

Formatos aceitos por `--format`:

- `exports`
- `dotenv`

Formatos aceitos por `--formatInput`:

- `parameter`
- `json`

Observação: `formatInput` não possui validação explícita para valores desconhecidos; nesses casos, os parâmetros são ignorados pelo `switch`.

## Estrutura atual

- `aws-env.go`: código fonte do utilitário.
- `go.mod`: definição do módulo Go e dependências.
- `build.sh`: compila binários para `darwin`, `linux` e `windows`, incluindo `darwin/arm64` para Apple Silicon.
- `Makefile`: delega `make build` para `bash build.sh`.
- `bin/`: binários versionados usados como artefatos de distribuição.
- `.github/workflows/build-binaries.yml`: recompila binários com matrix `GOOS`/`GOARCH` em pushes para `main` e commita alterações geradas.
- `LICENSE`: licença MIT herdada do projeto original.

O projeto possui `go.mod` com dependência em `github.com/aws/aws-sdk-go`. O `go.sum` pode ser gerado por `go mod tidy` ou pelo workflow de build ao resolver dependências.

## Build e release

Com Go disponível:

```sh
make build
```

O script atual executa:

```sh
GOOS=<os> GOARCH=<arch> go build -v -o bin/aws-env-<os>-<arch>
```

O histórico também menciona um build Linux amd64 estático para Docker:

```sh
CGO_ENABLED=0 go build -o aws-env-linux ./aws-env.go
```

Antes de atualizar binários em `bin/`, confirme:

- versão de Go usada;
- se o build precisa ser estático para a imagem base;
- compatibilidade com `linux/amd64`, que é o alvo mais importante para uso em Docker;
- se o binário sem sufixo `bin/aws-env-linux` ainda é esperado por alguma imagem interna.

## Requisitos de uso em runtime

Aplicações/containers que usam este projeto precisam fornecer:

- `AWS_ENV_PATH`: caminho base no Parameter Store, por exemplo `/prod/minha-app/`.
- `AWS_REGION`: região da AWS onde os parâmetros estão.
- Credenciais AWS válidas, preferencialmente via IAM Role, task role ou mecanismo equivalente da plataforma.
- Permissões IAM para `ssm:GetParametersByPath` no caminho configurado.
- Permissões KMS quando os parâmetros `SecureString` usam uma chave gerenciada pelo cliente.

Não coloque credenciais AWS fixas dentro da imagem Docker.

## Cuidados ao evoluir

- Preserve o contrato de saída: muitas aplicações podem depender de `eval $(aws-env)`.
- Qualquer mudança no quoting de valores pode quebrar segredos com espaços, quebras de linha ou caracteres especiais.
- `OutputParameter` assume que o nome do parâmetro começa exatamente com `AWS_ENV_PATH`; mudanças nessa regra devem ser testadas com caminhos com e sem barra final.
- `OutputParameterByJsonInputType` ignora JSON inválido silenciosamente; alterar isso pode mudar comportamento em produção.
- Erros da AWS hoje causam `log.Panic`; antes de mudar para erro amigável, avalie como os entrypoints Docker tratam falha no startup.
- O projeto não tem testes automatizados. Ao alterar parsing, formatação ou paginação, adicione testes de unidade para as funções puras primeiro.
- Evite atualizar binários versionados sem registrar claramente fonte, comando de build e plataforma usada.

## Melhorias recomendadas

- Restaurar ou recriar `README.md` com uso atual interno, incluindo exemplos Docker.
- Manter `go.mod` e `go.sum` atualizados para builds reprodutíveis.
- Adicionar testes para `OutputParameter`, `OutputParameterByJsonInputType`, `FormatExport` e `FormatEnv`.
- Validar `--formatInput` e falhar rápido para valores desconhecidos.
- Revisar escaping/quoting para formatos `exports` e `dotenv`.
- Documentar qual binário é consumido pelas imagens Docker internas.
- Considerar pipeline de release para gerar binários de forma reprodutível.

## Validação local

Neste ambiente de inspeção, `go` não está disponível no `PATH`, então o build não foi executado. A validação feita foi por leitura do código, histórico Git e metadados dos binários existentes.
