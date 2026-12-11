#!/usr/bin/env bash
# =========================================================================
#  publier.sh : publie le site en ne régénérant QUE ce qui a changé
#
#  Utilisation (terminal de VS Code, dans le dossier SiteWeb) :
#     ./publier.sh           publication rapide (pages modifiées seulement)
#     ./publier.sh --tout    rendu complet puis publication (≈ 3 min)
#     ./publier.sh --essai   montre ce qui serait régénéré, sans publier
#
#  Le script retient le dernier commit publié dans .derniere-publication
#  (fichier local, ignoré par Git). Il régénère les .qmd modifiés depuis,
#  copie dans _site les PDF / images ajoutés ou modifiés, puis lance
#  « quarto publish gh-pages --no-render ».
#  Si _quarto.yml, styles.css ou index.qmd ont changé, tout est régénéré
#  (le menu et l'apparence concernent toutes les pages).
# =========================================================================
set -euo pipefail
cd "$(dirname "$0")"
# Deux PC publient ce site : récupérer d'abord ce que l'autre a envoyé sur GitHub. Sans cela, ses pages disparaîtraient du
# site en ligne (arrivé le 11/12/2026). En cas d'échec (pas de réseau, conflit), rien n'est publié.
if [ "${1:-}" != "--essai" ]; then
  git fetch -q origin main || { echo "⛔ ARRÊT : GitHub ne répond pas. Rien n'a été publié, réessayez plus tard."; exit 1; }
  RETARD=$(git rev-list --count HEAD..origin/main)
  if [ "$RETARD" -gt 0 ]; then
    echo "→ L'autre PC a envoyé $RETARD changement(s) : je les récupère avant de publier."
    if ! git pull -q --rebase --autostash origin main; then
      git rebase --abort 2>/dev/null || true
      echo "⛔ ARRÊT : les changements des deux PC touchent les mêmes lignes. Rien n'a été publié, rien n'est perdu."
      echo "   Demandez à Claude : « fusionne les changements des deux PC »."
      exit 1
    fi
    [ -z "$(git ls-files -u)" ] || { echo "⛔ ARRÊT : un fichier pas encore enregistré est en conflit (il est gardé dans « git stash »). Rien n'a été publié."; exit 1; }
    exec ./publier.sh "$@"                                           # relancer : ce script a pu changer lui aussi
  fi
fi
python3 verifier_scripts.py || exit 1                                # garde-fou : jamais de mode tableau cassé en ligne

REF_FICHIER=".derniere-publication"
MODE="${1:-}"

rendu_complet() { echo "→ Rendu complet du site…"; quarto render; }

if [[ "$MODE" == "--tout" || ! -f "$REF_FICHIER" || ! -d _site ]]; then
    [[ "$MODE" == "--essai" ]] && { echo "Rendu complet nécessaire (première fois ou _site absent)."; exit 0; }
    rendu_complet
else
    REF="$(cat "$REF_FICHIER")"
    # Fichiers modifiés depuis la dernière publication (commités ou non) + nouveaux fichiers
    mapfile -t MODIFIES < <( { git diff --no-renames --name-only "$REF" --; git ls-files --others --exclude-standard; } | sort -u )
    mapfile -t SUPPRIMES < <( git diff --no-renames --name-only --diff-filter=D "$REF" -- )

    if printf '%s\n' "${MODIFIES[@]}" | grep -qE '^(_quarto[^/]*\.yml|styles\.css|index\.qmd|_nouvel-onglet\.html|_tableau\.html|_ma-seance\.html|_compteur\.html|_taille\.html|_taille-tete\.html|sw\.js)$'; then
        [[ "$MODE" == "--essai" ]] && { echo "Configuration ou apparence modifiée : rendu complet nécessaire."; exit 0; }
        rendu_complet
    else
        PAGES=(); FICHIERS=()
        for f in "${MODIFIES[@]}"; do
            [[ -f "$f" ]] || continue
            case "$f" in
                _*|*/_*|.*) ;;                                   # fichiers internes (non publiés)
                *.qmd) PAGES+=("$f") ;;
                *.pdf|*.png|*.jpg|*.jpeg|*.svg|*.gif|*.webp|*/tp-informatique/*.py|*/exercices-sesamath/*|gestion/*|copie/*|automatismes/*|python/*) FICHIERS+=("$f") ;;
            esac
        done
        if [[ "$MODE" == "--essai" ]]; then
            echo "Pages à régénérer (${#PAGES[@]}) :";   printf '   %s\n' "${PAGES[@]}"
            echo "Fichiers à copier (${#FICHIERS[@]}) :"; printf '   %s\n' "${FICHIERS[@]}"
            echo "Fichiers à retirer (${#SUPPRIMES[@]}) :"; printf '   %s\n' "${SUPPRIMES[@]}"
            exit 0
        fi
        for f in "${PAGES[@]}"; do echo "→ $f"; quarto render "$f" > /dev/null; done
        for f in "${FICHIERS[@]}"; do mkdir -p "_site/$(dirname "$f")"; cp "$f" "_site/$f"; done
        for f in "${SUPPRIMES[@]}"; do
            case "$f" in
                *.qmd) rm -f "_site/${f%.qmd}.html" ;;
                *) rm -f "_site/$f" ;;
            esac
        done
        [[ ${#PAGES[@]} -eq 0 && ${#FICHIERS[@]} -eq 0 && ${#SUPPRIMES[@]} -eq 0 ]] && echo "Aucune modification depuis la dernière publication."
    fi
fi

V="$(date '+%d/%m à %Hh%M')"; { grep -rl "__VERSION_TABLEAU__" _site --include=*.html || true; } | while read -r f; do sed -i "s|__VERSION_TABLEAU__|$V|g" "$f"; done   # date de la version, affichée sur l'iPad
python3 liste_hors_ligne.py _site                                   # liste pour « Préparer le hors ligne » (iPad)
[[ -f sw.js ]] && cp sw.js _site/sw.js
echo "→ Publication sur GitHub Pages…"
quarto publish gh-pages --no-render --no-prompt
git rev-parse HEAD > "$REF_FICHIER"
echo "✔ Site publié."

# Sauvegarde PRIVÉE des sources (.tex, cahier de texte, outils) : voir ~/Outils/sauvegarder.sh
if [ -z "${GESTION_EN_LIGNE:-}" ] && [ -x "$HOME/Outils/sauvegarder.sh" ]; then   # (pas depuis l'outil en ligne : GitHub n'a pas votre dossier)
    echo "→ Sauvegarde privée des sources…"
    "$HOME/Outils/sauvegarder.sh" || echo "  (sources non sauvegardées cette fois ; le site, lui, est bien publié)"
fi
