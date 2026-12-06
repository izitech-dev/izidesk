#!/usr/bin/env bash
#
# Aplica a marca IZIDESK sobre um checkout do RustDesk.
# Uso: scripts/apply-branding.sh <caminho-do-rustdesk>
#
# Lê os valores de branding/config.env. NENHUM segredo é usado aqui:
# a chave do servidor embutida é a PÚBLICA.
set -euo pipefail

RUSTDESK_DIR="${1:?uso: apply-branding.sh <caminho-do-rustdesk>}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck disable=SC1091
source "$REPO_ROOT/branding/config.env"

# A edição Operador é outro programa, com nome próprio (IZIDESK-Operador): assim ela tem
# pasta, configuração e endereço de link separados e convive com o IZIDESK do cliente no
# mesmo computador. O nome não leva espaço: ele vira esquema de link e chave de registro.
APP_NAME="${IZIDESK_APP_NAME:-$APP_NAME}"
if ! printf '%s' "$APP_NAME" | grep -Eq '^[A-Za-z][A-Za-z0-9-]*$'; then
  echo "ERRO: nome de programa inválido: $APP_NAME" >&2
  exit 1
fi

CFG="$RUSTDESK_DIR/libs/hbb_common/src/config.rs"
if [ ! -f "$CFG" ]; then
  echo "ERRO: não encontrei $CFG (o checkout do RustDesk trouxe o submódulo hbb_common?)" >&2
  exit 1
fi

echo "== Aplicando marca =="
echo "   APP_NAME = $APP_NAME"
echo "   servidor = $RENDEZVOUS_SERVER"

# 1) Nome do aplicativo (troca o nome em quase todos os textos, desliga a busca de
#    atualização no site deles e passa a usar o link <app>://).
sed -i "s/RwLock::new(\"RustDesk\".to_owned())/RwLock::new(\"${APP_NAME}\".to_owned())/" "$CFG"

# 1b) A pasta dos registros: "Registros" no lugar de "log" (pedido do dono em 06/12/2026: as
#     pastas com nome profissional). As subpastas em português saem do IZIDESK
#     (src/izidesk.rs, pasta_de_registro); a pasta antiga "log" passa para "Registros\Antigos".
sed -i 's|            path.push("log");|            path.push("Registros");|' "$CFG"

# 2) Servidor de rendezvous embutido.
sed -i "s|pub const RENDEZVOUS_SERVERS: &\[&str\] = &\[\"[^\"]*\"\];|pub const RENDEZVOUS_SERVERS: \&[\&str] = \&[\"${RENDEZVOUS_SERVER}\"];|" "$CFG"

# 3) Chave PÚBLICA do servidor embutida (exige que só o cliente IZIDESK use o relé).
sed -i "s|pub const RS_PUB_KEY: &str = \"[^\"]*\";|pub const RS_PUB_KEY: \&str = \"${RS_PUB_KEY}\";|" "$CFG"

# 4) Nome do executavel. O instalador procura "<APP_NAME>.exe"; se o exe nascer como
#    rustdesk.exe, a instalacao falha ("nao encontra IZIDESK.exe"). Trocar o BINARY_NAME.
CMAKE="$RUSTDESK_DIR/flutter/windows/CMakeLists.txt"
if [ -f "$CMAKE" ]; then
  sed -i "s/set(BINARY_NAME \"rustdesk\")/set(BINARY_NAME \"${APP_NAME}\")/" "$CMAKE"
fi

# 5) Os dados que aparecem nas Propriedades do programa instalado (Runner.rc): a versão do
#    IZIDESK no lugar da do Flutter, o número da compilação no quarto campo e, na edição
#    Operador, o nome dela. "IZIDESK-Operador" é o nome do arquivo; exibido, vai com espaço.
RC="$RUSTDESK_DIR/flutter/windows/runner/Runner.rc"
VERSAO="${IZIDESK_VERSION:-2.0}"
COMPILACAO="${IZIDESK_BUILD:-0}"
if ! printf '%s' "$VERSAO" | grep -Eq '^[0-9]+(\.[0-9]+){0,2}$' || ! printf '%s' "$COMPILACAO" | grep -Eq '^[0-9]+$'; then
  echo "ERRO: versão ou número de compilação inválido: $VERSAO / $COMPILACAO" >&2
  exit 1
fi
IFS=. read -r V1 V2 V3 _ <<< "${VERSAO}.0.0"
NOME_EXIBIDO="${APP_NAME//-/ }"
if [ -f "$RC" ]; then
  sed -i "s/^#define VERSION_AS_NUMBER FLUTTER_VERSION_MAJOR,.*/#define VERSION_AS_NUMBER ${V1},${V2},${V3},${COMPILACAO}/" "$RC"
  sed -i "s/^#define VERSION_AS_STRING FLUTTER_VERSION\r\?\$/#define VERSION_AS_STRING \"${VERSAO}\"/" "$RC"
  sed -i "s/VALUE \"FileDescription\", \"IZIDESK\"/VALUE \"FileDescription\", \"${NOME_EXIBIDO}\"/" "$RC"
  sed -i "s/VALUE \"ProductName\", \"IZIDESK\"/VALUE \"ProductName\", \"${NOME_EXIBIDO}\"/" "$RC"
  sed -i "s/VALUE \"OriginalFilename\", \"IZIDESK.exe\"/VALUE \"OriginalFilename\", \"${APP_NAME}.exe\"/" "$RC"
  grep -q "^#define VERSION_AS_NUMBER ${V1},${V2},${V3},${COMPILACAO}" "$RC" || { echo "FALHOU: versão do arquivo no Runner.rc"; exit 1; }
  grep -q "^#define VERSION_AS_STRING \"${VERSAO}\"" "$RC" || { echo "FALHOU: versão do produto no Runner.rc"; exit 1; }
  grep -q "VALUE \"ProductName\", \"${NOME_EXIBIDO}\"" "$RC" || { echo "FALHOU: nome do produto no Runner.rc"; exit 1; }
  echo "   versão exibida = ${VERSAO} (arquivo ${V1}.${V2}.${V3}.${COMPILACAO}) | nome exibido = ${NOME_EXIBIDO}"
fi

echo "== Resultado =="
grep -n "set(BINARY_NAME" "$CMAKE" 2>/dev/null | head -1
grep -n 'RwLock::new("'"${APP_NAME}"'".to_owned())' "$CFG" || { echo "FALHOU: APP_NAME"; exit 1; }
grep -n 'path.push("Registros");' "$CFG" || { echo "FALHOU: pasta dos registros"; exit 1; }
grep -n "RENDEZVOUS_SERVERS:" "$CFG" | head -1
grep -n "RS_PUB_KEY:" "$CFG" | head -1
echo "== Marca aplicada com sucesso =="
