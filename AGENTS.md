# AGENTS.md

Version : 1.1.7  
Dernière mise à jour : 2026-12-06 (Europe/Paris)

## Objectif

PowerShell-MCP-Windows est un serveur MCP Windows portable et autonome. L'utilisateur extrait l'archive dans le dossier de son choix, configure son tunnel, puis lance le programme depuis ce dossier.

## Règles impératives

- Communication, documentation, commits, issues et demandes de fusion en français.
- Code, variables, fonctions, types et identifiants en anglais.
- Une seule demande de fusion de travail manuelle ouverte à la fois.
- Dependabot peut maintenir jusqu'à une PR ouverte par écosystème (npm et GitHub Actions) ; fusionner chaque mise à jour individuellement.
- Toute évolution passe par une branche et une demande de fusion vers main.
- La CI GitHub Actions doit valider le SHA exact de la demande de fusion avant fusion.
- Ne jamais annoncer un test, un build ou une validation sans résultat CI observable.
- Ne jamais committer de secret, clé, jeton, certificat privé ou fichier de configuration personnel.
- Relire les fichiers courants et leur SHA avant toute modification.
- Ne jamais écraser ou réinitialiser des changements locaux de l'utilisateur.

## Architecture

- Serveur MCP Node.js en transport stdio, lancé comme processus enfant par le client officiel OpenAI tunnel-client.
- Distribution portable uniquement : aucun mode d'installation Program Files, aucune copie obligatoire dans un emplacement système.
- Setup.cmd et Start.cmd exécutent les scripts depuis le dossier extrait.
- Le programme doit fonctionner depuis un chemin utilisateur, un disque secondaire ou un dossier contenant des espaces.
- Utiliser un identifiant Secure MCP Tunnel distinct de celui du serveur principal.
- Ne pas introduire Cloudflare Tunnel.
- Le serveur MCP peut être lancé avec élévation Windows afin que les commandes PowerShell utilisent le jeton administrateur du processus parent.
- Le tunnel est un transport privé sortant ; ne pas ouvrir de port entrant sur Windows.
- Setup.cmd et Start.cmd partagent un verrou exclusif local sous .powershell-mcp-data pour empêcher les installations ou démarrages simultanés sous le même profil Windows.
- Chaque compte Windows ou machine indépendant doit utiliser son propre tunnel ID.

## Accès PowerShell et environnement

L'exécution PowerShell arbitraire avec les droits du processus est une fonctionnalité explicite. Ne pas ajouter de liste blanche de commandes ni de bridage fonctionnel artificiel.

- Accepter Windows PowerShell, PowerShell 7, les installations portables et les chemins personnalisés.
- Aucune vérification de signature Microsoft ni d'emplacement d'installation n'est requise.
- Node.js doit être résolu depuis PATH ; les installations utilisateur et portables sont acceptées.
- Préserver l'environnement Windows de l'utilisateur : PATH, PATHEXT, COMSPEC, TEMP, TMP et variables personnalisées.
- Ne pas reconstruire artificiellement l'environnement depuis le registre ni neutraliser les variables utilisateur.
- Ne pas ajouter de contrôles récursifs d'ACL ou de vérifications d'intégrité des arbres à chaque démarrage.

Le tunnel doit rester associé uniquement à l'organisation Platform et à l'espace de travail ChatGPT autorisés par le propriétaire. Ne jamais exposer le MCP sur un endpoint public non authentifié.

## Secrets

- La clé runtime OpenAI doit être référencée par env:CONTROL_PLANE_API_KEY.
- Sur Windows, la persister sous forme chiffrée DPAPI CurrentUser hors du dépôt.
- La charger en mémoire au lancement, sans l'afficher, la journaliser ou la placer dans les arguments de processus.
- Retirer la clé runtime de l'environnement avant de lancer les commandes PowerShell afin qu'elle ne soit pas héritée par les scripts arbitraires.
- Le tunnel ID n'est pas un secret, mais sa configuration reste locale.
- Ne jamais demander à l'utilisateur de communiquer une clé dans le chat.

## Qualité

- Node.js ESM et API MCP officielle.
- Tests automatisés via GitHub Actions sur Windows, avec Node.js 22, 24 et 26.
- npm run check découvre automatiquement les fichiers JavaScript des répertoires src/, test/, fixtures/ et scripts/.
- PSScriptAnalyzer analyse les scripts PowerShell ; les erreurs bloquent la CI, les avertissements non bloquants sont tolérés.
- Les scripts et modules PowerShell du runtime ainsi que le harness d'intégration Windows restent en UTF-8 avec BOM.
- Messages d'erreur explicites ; aucun fallback silencieux.
- Préserver stdout pour le protocole MCP ; les journaux vont sur stderr.
- Le workflow CI exécute npm audit --audit-level=high et la revue des dépendances des PR.
- Épingler les actions GitHub par SHA de commit complet, avec un commentaire de version ; Dependabot assure le suivi.
- Les étapes checkout utilisent persist-credentials: false sauf besoin documenté.
- CodeQL analyse le code JavaScript/TypeScript.
- Les mises à jour Dependabot ne sont pas fusionnées automatiquement.
- La protection de main impose une PR et les contrôles requis avant fusion.
- Documenter les changements durables dans le même changement que le code.

## Documentation publique

- Le README sert d'entrée rapide aux utilisateurs.
- Les procédures détaillées vont dans docs/INSTALLATION.md, l'architecture et les limites dans docs/ARCHITECTURE.md, les tests dans docs/TESTING.md et les workflows de maintenance dans docs/MAINTENANCE.md.
- Chaque information durable doit avoir une source canonique.
- Les documents publics décrivent le comportement réellement présent et les limites ; ne jamais présenter une simulation CI comme une validation sur installation réelle.
