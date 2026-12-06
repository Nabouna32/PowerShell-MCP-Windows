# Tests et intégration continue

## Principes

La CI vérifie les comportements importants sur Windows. Elle ne constitue pas une validation d'installation réelle sur le PC de l'utilisateur.

## Couverture

| Domaine | Contrôles |
|---|---|
| Scripts PowerShell | Analyse syntaxique, encodage UTF-8 avec BOM, PSScriptAnalyzer. |
| Setup et Start | Exécution depuis le dossier extrait, chemins avec espaces, sélection PowerShell depuis PATH ou POWERSHELL_MCP_EXECUTABLE, absence de redirection Program Files et de marqueur portable. |
| Environnement | Préservation de PATH, TEMP, TMP, PATHEXT, variables Node et variables TLS ; npm utilise sa configuration locale sans neutraliser l'environnement utilisateur. |
| Node.js | Détection depuis PATH, Node.js 22 ou supérieur et npm.cmd associé, y compris les chemins utilisateur/portables. |
| Tunnel | Profils et état locaux, initialisation du client tunnel, diagnostic, conservation des données locales et DPAPI CurrentUser. |
| Mises à jour | Extraction contrôlée de l'archive, validation SHA-256, staging, remplacement des fichiers applicatifs et retour arrière. |
| MCP | Transport stdio, découverte et appel de l'outil, scripts multilignes, sorties stdout/stderr, codes de sortie, timeout, concurrence et arrêt des processus descendants. |
| Secrets | La clé runtime n'est ni affichée ni transmise aux processus PowerShell enfants. |

## Moteurs PowerShell

Le workflow vérifie le fonctionnement avec Windows PowerShell fourni par Windows et avec le PowerShell 7 disponible sur le runner GitHub. La CI n'impose plus une version PowerShell 7 précise ni une empreinte de son exécutable. Setup/Start acceptent les moteurs PowerShell accessibles depuis PATH ou définis par l'utilisateur.

Cette matrice est un échantillon de test, pas une liste blanche. Une version PowerShell non présente sur le runner reste sélectionnable si elle fonctionne avec les scripts du projet.

## Node.js

Les jobs Node.js 22, 24 et 26 s'exécutent en parallèle sur Windows. Le package exige Node.js 22 ou supérieur ; les chemins d'installation utilisateur et portables sont acceptés.

## Limites des tests

La CI ne prouve pas l'authentification avec une clé runtime réelle, l'association à un espace de travail ChatGPT réel, la disponibilité réseau du PC cible ni la conservation réelle du profil tunnel sur la machine utilisateur. Ces points nécessitent une validation manuelle sur une installation réelle.
