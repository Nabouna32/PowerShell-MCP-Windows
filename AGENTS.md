# AGENTS.md

Version : 1.1.6  
Dernière mise à jour : 2026-12-06 10:02:00 (Europe/Paris)

## Objectif

PowerShell-MCP-Windows est un serveur MCP de maintenance Windows indépendant de Nabouna-MCP. Il est conçu pour rester disponible lorsque le serveur principal est en panne.

## Règles impératives

- Communication, documentation, commits, issues et demandes de fusion en français.
- Code, variables, fonctions, types et identifiants en anglais.
- Une seule demande de fusion de travail manuelle ouverte à la fois.
- Dependabot peut maintenir jusqu'à une PR ouverte par écosystème (npm et GitHub Actions) ; ces mises à jour restent examinées et fusionnées individuellement.
- Toute évolution passe par une branche et une demande de fusion vers `main`.
- La CI GitHub Actions doit valider le SHA exact de la demande de fusion avant fusion.
- Ne jamais annoncer un test, un build ou une validation sans résultat CI observable.
- Ne jamais committer de secret, clé, jeton, certificat privé ou fichier de configuration personnel.
- Relire les fichiers courants et leur SHA avant toute modification.
- Ne jamais écraser ou réinitialiser des changements locaux de l'utilisateur.

## Architecture

- Serveur MCP Node.js en transport stdio, lancé comme processus enfant par le client officiel OpenAI `tunnel-client`.
- Le processus de lancement et le serveur MCP doivent être indépendants de Nabouna-MCP.
- Utiliser un identifiant Secure MCP Tunnel distinct de celui du serveur principal.
- Ne pas introduire Cloudflare Tunnel dans ce projet.
- Le serveur MCP doit pouvoir être lancé avec élévation Windows afin que les commandes PowerShell s'exécutent avec le jeton administrateur du processus parent.
- Le tunnel est un transport privé sortant ; ne pas ouvrir de port entrant sur Windows.
- `Setup.cmd` et `Start.cmd` doivent partager un verrou exclusif local dans `%LOCALAPPDATA%` pour empêcher les installations ou démarrages simultanés sous le même profil Windows.
- `Invoke-TunnelClient` doit arrêter explicitement l'arbre de processus si le lanceur est interrompu avant la fin normale du client.
- Chaque compte Windows ou machine indépendant doit utiliser son propre tunnel ID ; le verrou local n'est pas distribué.

## Accès PowerShell

L'exécution PowerShell arbitraire avec les droits du processus est une fonctionnalité explicite du produit. Ne pas ajouter de liste blanche de commandes ni de bridage fonctionnel artificiel.

Cette capacité est extrêmement sensible : le tunnel doit rester associé uniquement à l'organisation Platform et à l'espace de travail ChatGPT autorisés par le propriétaire. La création nécessite Tunnels Read + Manage ; la clé runtime doit disposer uniquement de Tunnels Read + Use. Ne jamais exposer le MCP sur un endpoint public non authentifié.

## Secrets

- La clé runtime OpenAI doit être référencée par `env:CONTROL_PLANE_API_KEY`.
- Sur Windows, la persister uniquement sous forme chiffrée DPAPI CurrentUser hors du dépôt.
- La charger en mémoire au lancement, sans l'afficher, la journaliser ou la placer dans les arguments de processus.
- Le tunnel ID n'est pas un secret, mais sa configuration reste locale.
- Ne jamais demander à l'utilisateur de communiquer une clé dans le chat.

## Qualité et sécurité

- Node.js ESM et API MCP officielle.
- Tests automatisés via GitHub Actions sur Windows, avec vérification Node.js 22, 24 et 26.
- `npm run check` doit découvrir automatiquement tous les fichiers `.js` et `.mjs` des répertoires `src/`, `test/`, `fixtures/` et `scripts/` ; ne pas maintenir une liste de fichiers en dur.
- PSScriptAnalyzer 1.25.0, version épinglée, analyse les scripts PowerShell ; tous les diagnostics Error et Warning bloquent la CI sans exception.
- Les cinq scripts et modules PowerShell du runtime, ainsi que le harness d'intégration Windows, doivent être en UTF-8 avec BOM.
- Messages d'erreur explicites ; aucun fallback silencieux. Si la terminaison d'un processus échoue, l'appel doit échouer explicitement et signaler que le processus peut rester actif, jamais attendre indéfiniment.
- Préserver la sortie stdout du protocole MCP : les journaux du serveur vont sur stderr.
- Le workflow CI exécute `npm audit --audit-level=high` et la revue des dépendances des PR.
- Épingler toutes les actions GitHub par SHA de commit complet, avec un commentaire de version ; Dependabot assure le suivi des mises à jour.
- Les étapes checkout doivent utiliser `persist-credentials: false` sauf besoin documenté et validé.
- CodeQL analyse le code JavaScript/TypeScript ; il ne remplace pas PSScriptAnalyzer pour PowerShell.
- Les définitions et calendriers des contrôles automatisés sont maintenus dans `.github/workflows/` et `.github/dependabot.yml`. Ne pas recopier leurs paramètres détaillés dans le README.
- Les mises à jour Dependabot ne sont pas fusionnées automatiquement.
- La protection de `main` doit imposer une PR et les contrôles requis « Vérifications Windows » et « Analyse JavaScript et TypeScript » avant fusion. Les règles de protection sont configurées dans les paramètres GitHub du dépôt.
- Documenter les changements durables dans le même changement que le code.

## Documentation publique

- Le README sert d'entrée rapide aux utilisateurs ; il ne doit pas devenir un journal d'implémentation ou de CI.
- Les procédures détaillées vont dans `docs/INSTALLATION.md`, l'architecture et les limites de confiance dans `docs/ARCHITECTURE.md`, les tests dans `docs/TESTING.md` et les workflows de maintenance dans `docs/MAINTENANCE.md`.
- Chaque information durable doit avoir une source canonique. Les autres fichiers renvoient vers cette source au lieu de recopier les détails.
- Les documents publics décrivent le comportement réellement présent, les prérequis, les risques et les limites ; ne jamais présenter une simulation CI comme une validation sur installation réelle.
