#!/bin/bash
# Compila e instala o Zoom Auto Admit em ~/Applications, e abre o app.
set -euo pipefail
cd "$(dirname "$0")"

# "bash build.sh" (e não "./build.sh") para funcionar mesmo se o arquivo vier
# sem a marca de executável, como acontece ao baixar o ZIP pelo site do GitHub.
bash build.sh

DEST="$HOME/Applications/ZoomAutoAdmit.app"
pkill -x ZoomAutoAdmit 2>/dev/null || true
mkdir -p "$HOME/Applications"

if [ -d "$DEST" ]; then
  # Cada compilação tem uma assinatura nova, e o macOS amarra a permissão de
  # Acessibilidade à assinatura. Zeramos a permissão antiga (só a deste app)
  # para o macOS pedir de novo, em vez de deixar uma chave "ligada" que não vale.
  tccutil reset Accessibility app.zoomautoadmit >/dev/null 2>&1 || true
fi

rm -rf "$DEST"
cp -R build/ZoomAutoAdmit.app "$DEST"
open "$DEST"

cat <<'EOF'

Instalado em ~/Applications/ZoomAutoAdmit.app e aberto (ícone de porta na barra de menus).

Falta 1 passo, só na primeira vez (ou depois de atualizar):
  Ajustes do Sistema > Privacidade e Segurança > Acessibilidade > ligue "ZoomAutoAdmit".
EOF
