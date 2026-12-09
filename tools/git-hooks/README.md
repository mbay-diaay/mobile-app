# Hooks git (optionnels)

`pre-push` lance `./tools/check_analyze.sh` (même commande que la CI).

```bash
# activer pour ce clone seulement
git config core.hooksPath tools/git-hooks

# désactiver
git config --unset core.hooksPath
```

Sans ce réglage, les agents et humains doivent quand même passer par `./tools/check_analyze.sh` avant push (règle `.cursor/rules/flutter-analyze-before-push.mdc`).
