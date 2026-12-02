#!/usr/bin/env bash
set -euo pipefail

# Sempre des de l'arrel del repo, s'executi des d'on s'executi
cd "$(dirname "$0")"

rm -f examens.7z
7zz a -p -mhe=on examens.7z Examens/
