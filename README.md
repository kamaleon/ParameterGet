# ParameterGet / aws-env

Utilitario para carregar variaveis de ambiente de aplicacoes a partir do AWS Systems Manager Parameter Store.

Este projeto mantem binarios do `aws-env` que sao embarcados em imagens Docker internas. No startup do container, o binario consulta o Parameter Store, imprime comandos de exportacao e permite que a aplicacao receba suas configuracoes por variaveis de ambiente.

## Para que serve

O `aws-env` resolve o problema de entregar configuracoes e segredos para aplicacoes em containers sem gravar esses valores na imagem Docker.

O fluxo esperado e:

1. Os parametros da aplicacao sao cadastrados no AWS Parameter Store.
2. A imagem Docker recebe um binario deste repositorio, normalmente como `/bin/aws-env`.
3. O container informa `AWS_ENV_PATH`, `AWS_REGION` e credenciais AWS via IAM Role ou mecanismo equivalente.
4. O comando de inicializacao executa `eval $(aws-env)` antes de iniciar a aplicacao.

Exemplo:

```sh
eval $(aws-env) && ./start-application
```

## Como os parametros viram variaveis

Com parametros cadastrados assim:

```sh
aws ssm put-parameter \
  --name /prod/my-app/DB_USERNAME \
  --value "username" \
  --type SecureString \
  --key-id "alias/aws/ssm" \
  --region us-east-1

aws ssm put-parameter \
  --name /prod/my-app/DB_PASSWORD \
  --value "secret-password" \
  --type SecureString \
  --key-id "alias/aws/ssm" \
  --region us-east-1
```

Executar:

```sh
AWS_ENV_PATH=/prod/my-app/ AWS_REGION=us-east-1 ./aws-env
```

Gera uma saida semelhante a:

```sh
export DB_USERNAME=$'username'
export DB_PASSWORD=$'secret-password'
```

Por isso o uso comum e envolver a chamada com `eval`:

```sh
eval $(AWS_ENV_PATH=/prod/my-app/ AWS_REGION=us-east-1 ./aws-env) && env
```

Se `AWS_ENV_PATH` nao estiver definido, o programa finaliza sem buscar parametros. Esse comportamento permite executar imagens localmente sem acesso ao Parameter Store.

## Requisitos de runtime

O ambiente que executa o binario precisa fornecer:

- `AWS_ENV_PATH`: caminho base no Parameter Store, por exemplo `/prod/my-app/`.
- `AWS_REGION`: regiao AWS onde os parametros estao.
- Credenciais AWS validas pela cadeia padrao do AWS SDK for Go.
- Permissao IAM para `ssm:GetParametersByPath` no caminho informado.
- Permissao KMS correspondente quando os parametros `SecureString` usam uma chave gerenciada pelo cliente.

Preferencialmente use IAM Role, ECS Task Role, IRSA ou mecanismo equivalente. Nao grave credenciais AWS na imagem Docker.

## Uso em Docker

Exemplo generico:

```Dockerfile
FROM debian:stable-slim

COPY bin/aws-env-linux-amd64 /bin/aws-env
RUN chmod +x /bin/aws-env

CMD ["/bin/bash", "-c", "eval $(aws-env) && ./start-application"]
```

Muitas imagens usam `/bin/sh` por padrao. O formato de saida `export FOO=$'bar'` depende de comportamento compativel com Bash, especialmente para valores com quebra de linha. Quando usar o formato padrao `exports`, prefira executar o startup via `/bin/bash -c`.

Exemplo de execucao:

```sh
docker run \
  -e AWS_ENV_PATH=/prod/my-app/ \
  -e AWS_REGION=us-east-1 \
  my-app
```

Para desenvolvimento local, quando `AWS_ENV_PATH` nao e informado:

```sh
docker run my-app
```

## Flags

### `--recursive`

Busca parametros de forma recursiva abaixo de `AWS_ENV_PATH`.

Exemplo de parametros:

```text
/prod/my-app/db0/DB_PASSWORD
/prod/my-app/db1/DB_PASSWORD
```

Com:

```sh
eval $(AWS_ENV_PATH=/prod/my-app/ AWS_REGION=us-east-1 ./aws-env --recursive)
```

A saida sera:

```sh
export db0_DB_PASSWORD=$'secret-0'
export db1_DB_PASSWORD=$'secret-1'
```

Barras internas do caminho sao convertidas para `_`.

### `--format`

Define o formato de saida.

Valores aceitos:

- `exports`: padrao, imprime comandos `export` para uso com `eval`.
- `dotenv`: imprime linhas em formato `.env`.

Exemplo:

```sh
AWS_ENV_PATH=/prod/my-app/ AWS_REGION=us-east-1 ./aws-env --format=dotenv
```

Saida:

```env
DB_USERNAME="username"
DB_PASSWORD="secret-password"
```

Para gerar um arquivo `.env`:

```sh
AWS_ENV_PATH=/prod/my-app/ AWS_REGION=us-east-1 ./aws-env --format=dotenv > .env
```

### `--formatInput`

Define como o valor recebido do Parameter Store sera interpretado.

Valores usados pelo codigo atual:

- `parameter`: padrao, cada parametro vira uma variavel.
- `json`: interpreta o valor do parametro como um objeto JSON e exporta cada chave como uma variavel.

Exemplo de valor no Parameter Store:

```json
{
  "DB_USERNAME": "username",
  "DB_PASSWORD": "secret-password"
}
```

Execucao:

```sh
AWS_ENV_PATH=/prod/my-app/ AWS_REGION=us-east-1 ./aws-env --formatInput=json
```

Observacao: no codigo atual, JSON invalido e ignorado silenciosamente.

## Estrutura do repositorio

- `aws-env.go`: codigo fonte do utilitario.
- `go.mod`: definicao do modulo Go e dependencias.
- `build.sh`: script de build multi-plataforma.
- `Makefile`: executa `bash build.sh` via `make build`.
- `bin/`: binarios versionados.
- `.github/workflows/build-binaries.yml`: workflow que recompila e commita binarios quando ha push na `main`.
- `AGENTS.md`: orientacoes para evolucao e manutencao do projeto.
- `LICENSE`: licenca MIT.

## Build

O projeto e escrito em Go e usa o AWS SDK for Go.

Para gerar os binarios:

```sh
make build
```

O script atual gera artefatos para:

- `darwin/amd64`
- `darwin/arm64`
- `linux/386`
- `linux/amd64`
- `windows/386`
- `windows/amd64`

O build mais relevante para imagens Docker costuma ser Linux amd64:

```sh
CGO_ENABLED=0 go build -o bin/aws-env-linux-amd64 ./aws-env.go
```

Antes de atualizar binarios em `bin/`, registre a versao de Go usada, o comando executado e valide qual arquivo e consumido pelas imagens internas.

## Build automatico no GitHub Actions

O workflow `.github/workflows/build-binaries.yml` roda em pushes para a branch `main` e tambem pode ser executado manualmente por `workflow_dispatch`.

Ele possui tres jobs:

- `prepare`: executa `go mod tidy` e publica `go.mod`/`go.sum` como artefato.
- `build`: usa matrix por `GOOS`/`GOARCH` para compilar cada binario em paralelo.
- `commit`: baixa os artefatos, valida os binarios esperados e faz um unico commit quando ha mudancas.

Se os binarios ou arquivos de modulo mudarem, a action faz commit automatico com a mensagem:

```text
chore: update generated binaries [skip ci]
```

O workflow usa o `GITHUB_TOKEN` padrao, ignora pushes que alterem apenas `bin/**` e inclui `[skip ci]` na mensagem do commit automatico para evitar execucoes recursivas.

## Observacoes importantes

- Preserve o contrato de saida, pois aplicacoes podem depender de `eval $(aws-env)`.
- Alteracoes no escaping ou quoting podem afetar segredos com espacos, quebras de linha e caracteres especiais.
- O projeto possui `go.mod`; o `go.sum` sera gerado pelo fluxo de build quando as dependencias forem resolvidas.
- O projeto atual nao possui testes automatizados.
- O codigo usa `WithDecryption=true`; parametros `SecureString` exigem permissoes adequadas de SSM e KMS.
- Nunca inclua valores secretos nos binarios, na imagem Docker ou no repositorio.
