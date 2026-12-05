# Maintenance du dépôt

Version : 1.0.2  
Dernière mise à jour : 2026-12-05 22:31:30 (Europe/Paris)

Ce document aide les contributeurs et mainteneurs à comprendre les automatismes du dépôt. Les fichiers YAML restent les sources de vérité des calendriers, permissions et conditions d'exécution.

## Contrôles automatisés

| Contrôle | Définition | Fonction |
|---|---|---|
| CI Windows | [ci.yml](../.github/workflows/ci.yml) | Vérifications PowerShell, tests Windows et MCP, audit npm et revue des dépendances des PR. |
| CodeQL | [codeql.yml](../.github/workflows/codeql.yml) | Analyse JavaScript/TypeScript sur les PR, les changements de `main` et chaque semaine. |
| Dependabot | [dependabot.yml](../.github/dependabot.yml) | Vérification quotidienne des dépendances npm et des actions GitHub. |

## Dependabot

La configuration actuelle prévoit :

- deux écosystèmes suivis : npm et GitHub Actions ;
- une vérification quotidienne à 03:00, fuseau `Europe/Paris` ;
- les mises à jour majeures, mineures et correctives ;
- au maximum une PR ouverte par écosystème, soit potentiellement deux PR Dependabot simultanées ;
- aucune fusion automatique.

Le calendrier effectif est défini uniquement dans [`.github/dependabot.yml`](../.github/dependabot.yml). Modifiez ce fichier si l'horaire ou la fréquence doivent changer.

## Versions PowerShell

La matrice CI et les choix proposés par Setup sont volontairement alignés sur les mêmes versions testées : Windows PowerShell 5.1, PowerShell 7.6.6 LTS et PowerShell 7.7.0 stable. Lorsqu'une nouvelle version LTS ou stable doit être proposée, mettre à jour ensemble :

- les versions testées dans `.github/workflows/ci.yml` ;
- les versions proposées, les tags de release et les empreintes SHA-256 dans `scripts/Setup-PowerShell-MCP.ps1` ;
- les versions validées dans `docs/TESTING.md` et les choix décrits dans `docs/INSTALLATION.md`.

Ne pas faire pointer Setup vers une version PowerShell 7 qui n'a pas encore passé la matrice CI. Les archives sont installées en mode portable sous le dossier local du projet, leur SHA-256 et la signature Microsoft du binaire sont vérifiées ; ne pas remplacer une installation gérée par MSI, Microsoft Update ou winget.

## Parcours d'une mise à jour

1. Examiner le changement proposé par Dependabot et les notes de version du paquet ou de l'action.
2. Vérifier les changements majeurs et les éventuelles ruptures de compatibilité.
3. Examiner les résultats de Dependency Review, de npm audit et de CodeQL.
4. Attendre la réussite de la CI et de CodeQL sur le SHA exact de la PR.
5. Fusionner uniquement lorsque les contrôles requis et la revue sont terminés.

Une mise à jour automatique n'est pas une validation automatique du code.

## Épinglage des actions

Les actions GitHub des workflows sont référencées par SHA de commit complet, accompagné d'un commentaire indiquant leur version lisible. Cela évite qu'une étiquette de version déplacée modifie silencieusement le code exécuté.

Dependabot surveille toujours l'écosystème GitHub Actions et propose les mises à jour de SHA. Chaque changement reste soumis à la revue et aux contrôles CI.

Les étapes checkout utilisent `persist-credentials: false` : le jeton de lecture utilisé pour récupérer le dépôt n'est pas conservé dans la configuration Git locale, accessible ensuite aux scripts exécutés par le workflow.

## Protection de main

La branche `main` est protégée par les règles GitHub du dépôt. Les contrôles requis et la méthode de fusion doivent rester cohérents avec les paramètres de protection configurés sur GitHub. Les fichiers de workflow ne peuvent pas prouver à eux seuls que ces paramètres externes sont activés.

## Maintenance de la documentation

- README : découverte et démarrage rapide.
- `docs/INSTALLATION.md` : installation, configuration et dépannage.
- `docs/ARCHITECTURE.md` : architecture et frontières de sécurité.
- `docs/TESTING.md` : périmètre et limites des contrôles automatisés.
- `CONTRIBUTING.md` : règles de contribution.
- `SECURITY.md` : signalement et précautions de sécurité.

Évitez de recopier les horaires, versions et paramètres d'un workflow dans plusieurs documents. Référencez le fichier de configuration qui fait autorité.
