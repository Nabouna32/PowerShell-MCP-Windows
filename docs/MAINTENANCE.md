# Maintenance du dépôt

Version : 1.1.4  
Dernière mise à jour : 2026-12-06

Ce document décrit les automatisations réellement utilisées et les responsabilités de maintenance. Les fichiers YAML restent les sources de vérité des calendriers et permissions.

## Workflows

| Contrôle | Définition | Fonction |
|---|---|---|
| CI Windows | [ci.yml](../.github/workflows/ci.yml) | Tests Node.js, analyse syntaxique PowerShell, PSScriptAnalyzer, intégration Windows et vérifications du paquet. |
| CodeQL | [codeql.yml](../.github/workflows/codeql.yml) | Analyse JavaScript/TypeScript sur les PR, les changements de main et chaque semaine. |
| Dependabot | [dependabot.yml](../.github/dependabot.yml) | Vérification hebdomadaire des dépendances npm et des actions GitHub. |
| Versions des composants | [component-updates.yml](../.github/workflows/component-updates.yml) | Surveillance hebdomadaire de tunnel-client et des lignes LTS Node.js ; PR sans fusion automatique. |

## PowerShell

PowerShell est choisi par l'utilisateur. Setup et Start réutilisent le moteur qui les a lancés ; POWERSHELL_MCP_EXECUTABLE permet de désigner explicitement un autre exécutable. À défaut, pwsh.exe ou powershell.exe est recherché dans PATH.

Le projet n'impose ni version PowerShell, ni emplacement, ni signature Authenticode Microsoft. Il n'installe pas et ne met pas à jour PowerShell. Les versions présentes sur les runners CI servent uniquement à vérifier la compatibilité des scripts ; elles ne constituent pas une liste blanche de production.

## Node.js

Node.js 22 ou supérieur avec npm.cmd est requis par le package. Setup accepte les installations utilisateur et portables accessibles depuis PATH. Le manifeste scripts/component-versions.json suit les lignes LTS Node.js 22, 24 et 26 ; la CI les teste en parallèle.

La surveillance hebdomadaire vérifie les versions LTS et crée une PR si le manifeste doit évoluer. Elle ne modifie aucun PC et ne fusionne aucune PR automatiquement.

## Client tunnel

La version de tunnel-client et les SHA-256 des archives Windows AMD64/ARM64 sont consignés dans scripts/component-versions.json. Setup utilise ce manifeste pour télécharger l'archive officielle correspondante et vérifier son intégrité avant extraction.

Le SHA-256 épinglé permet de détecter une archive altérée ou corrompue par rapport au manifeste du dépôt. Ce contrôle n'authentifie pas indépendamment le propriétaire du dépôt contre une compromission du compte ou du workflow.

## Distribution et installation

Le dépôt publie une archive ZIP portable. L'utilisateur l'extrait dans le dossier de son choix et lance Setup.cmd, puis Start.cmd. Il n'existe pas de mode Program Files, de service Windows ou de copie obligatoire du runtime dans un emplacement système.

Setup installe les dépendances dans le dossier extrait, initialise les profils tunnel locaux par défaut et conserve les données dans .powershell-mcp-data. Les variables TUNNEL_CLIENT_PROFILE_DIR et TUNNEL_CLIENT_STATE_DIR déjà définies par l'utilisateur sont respectées.

npm ci s'exécute normalement, scripts de cycle de vie compris, avec la configuration, le cache et les variables npm habituels de l'utilisateur. Setup et l'updater ne créent pas de .npmrc imposé et ne neutralisent pas l'environnement npm.

## Secrets et privilèges

Le MCP est volontairement un outil d'administration. Il s'exécute avec les privilèges accordés par Windows et permet l'exécution PowerShell arbitraire ; aucune liste blanche de commandes n'est appliquée.

La clé runtime est saisie sans écho et stockée chiffrée par DPAPI CurrentUser hors du dépôt. Elle n'est ni affichée ni journalisée, et elle est retirée de l'environnement avant de lancer les commandes PowerShell. Toute personne autorisée à appeler le tunnel doit être considérée comme autorisée à administrer le PC.

## Mises à jour

Start consulte les Releases stables du dépôt et demande confirmation avant d'appliquer une version plus récente. Les fichiers applicatifs et tunnel-client sont préparés dans un staging, les données locales sont conservées et un retour arrière est tenté en cas d'échec.

L'archive et son fichier SHA-256 proviennent de la même Release GitHub : ce contrôle détecte une corruption de téléchargement, mais ne constitue pas une signature indépendante de l'éditeur.

## Maintenance planifiée

Le workflow component-updates.yml s'exécute chaque dimanche à 04:00, heure de Paris. Il surveille les versions officielles de tunnel-client et les lignes LTS Node.js. Les PR générées ne sont jamais fusionnées automatiquement.

Dependabot surveille npm et GitHub Actions chaque dimanche à 03:00, heure de Paris, avec au maximum une PR ouverte par écosystème. Les mises à jour restent soumises à revue et à CI verte ; aucune fusion automatique n'est activée.

## Validation réelle

La CI Windows vérifie le comportement automatisable. Elle ne remplace pas l'essai sur un vrai PC : authentification réelle du tunnel, clé runtime, élévation UAC, outils présents dans le PATH de l'utilisateur, arrêt propre et conservation des données. Ces points sont suivis dans l'issue [#16](https://github.com/Nabouna32/PowerShell-MCP-Windows/issues/16).
