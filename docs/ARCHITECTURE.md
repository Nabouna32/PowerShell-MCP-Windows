# Architecture

## Vue d'ensemble

PowerShell-MCP-Windows est un serveur MCP Node.js utilisant le transport stdio, lancé par le client OpenAI tunnel-client. Le tunnel est une connexion privée sortante : aucun port entrant n'est ouvert sur le PC.

    ChatGPT / espace de travail autorisé
              |
    OpenAI Secure MCP Tunnel
              |
    tunnel-client.exe
              | MCP stdio
    src/server.mjs
              | processus enfant
    PowerShell choisi par l'utilisateur
              |
    Windows

Le projet est indépendant de Nabouna-MCP et utilise son propre tunnel ID.

## Distribution portable

L'archive ZIP est le programme. L'utilisateur l'extrait dans le dossier de son choix et lance Setup.cmd, puis Start.cmd. Le runtime ne se copie pas dans Program Files et aucun marqueur de mode n'est nécessaire.

Le dossier d'exécution contient les scripts, le serveur Node, les dépendances, tunnel-client.exe, les profils, l'état et les fichiers temporaires. La configuration et le secret sont conservés sous .powershell-mcp-data/.

Le dossier peut se trouver dans un chemin utilisateur, un disque secondaire ou un chemin contenant des espaces. Aucun emplacement système n'est imposé.

## Environnement utilisateur

- PowerShell est sélectionné depuis POWERSHELL_MCP_EXECUTABLE lorsqu'il est défini, sinon depuis PATH ; le moteur qui a lancé Setup/Start peut également être réutilisé.
- Les installations PowerShell portables et les moteurs non signés par Microsoft sont acceptés.
- Node.js 22 ou supérieur et npm.cmd sont sélectionnés depuis PATH. L'installation peut être utilisateur ou portable.
- PATH, PATHEXT, COMSPEC, TEMP, TMP et les variables personnalisées de l'utilisateur ne sont pas reconstruits ni neutralisés.
- Les commandes PowerShell héritent de l'environnement normal du processus MCP. Aucune liste blanche de commandes n'est appliquée.

La version minimale Node.js correspond à la compatibilité déclarée par le package ; elle n'impose aucun emplacement d'installation.

## Configuration et secrets

Setup demande l'identifiant du tunnel et la clé runtime. La clé est saisie sans écho et protégée avec DPAPI CurrentUser dans .powershell-mcp-data/secrets/. La configuration non secrète est stockée dans .powershell-mcp-data/config.json.

Le serveur charge la clé en mémoire pour démarrer le tunnel. Il retire CONTROL_PLANE_API_KEY de son environnement avant d'exécuter les commandes PowerShell afin de ne pas la transmettre aux scripts arbitraires. La clé n'est pas affichée, journalisée ou passée en argument de processus.

DPAPI CurrentUser lie le secret au compte Windows qui l'a créé. Le déplacement du dossier vers un autre compte ou une autre machine nécessite une nouvelle configuration de clé.

## Démarrage et verrou

Setup et Start utilisent le moteur PowerShell de l'utilisateur et demandent l'élévation UAC nécessaire. Le MCP conserve les privilèges du processus ; les commandes exécutées disposent donc des droits administrateur lorsque le processus est élevé.

Un verrou exclusif local sous .powershell-mcp-data/runtime.lock empêche deux installations ou démarrages simultanés sous le même profil Windows. Il est libéré à la fermeture du processus.

## Client tunnel

Le manifeste scripts/component-versions.json épingle la version du client tunnel et les SHA-256 des archives Windows AMD64/ARM64. Setup télécharge l'archive correspondante, extrait tunnel-client.exe et vérifie l'empreinte avant de l'utiliser. Cette vérification détecte les corruptions et écarts par rapport au manifeste ; elle n'est pas un mécanisme de restriction des commandes.

## Mises à jour

Start consulte l'API GitHub officielle pour détecter une Release stable plus récente. Une confirmation est demandée avant le téléchargement. L'archive est extraite dans un dossier temporaire, puis les fichiers applicatifs, dépendances et client tunnel sont préparés avant remplacement.

La configuration, le secret DPAPI, les profils et l'état ne font pas partie des cibles de remplacement. Le remplacement utilise une sauvegarde et tente un retour arrière si une étape échoue. Le helper est copié dans un fichier temporaire pour éviter de remplacer le script actuellement chargé.

Le SHA-256 de l'archive permet de détecter une corruption par rapport au fichier de somme publié dans la même Release. Il ne constitue pas une authentification indépendante de l'éditeur contre la compromission du dépôt ou du compte propriétaire.

## Limites de confiance

Le propriétaire choisit de lancer un outil administrateur qui exécute des commandes arbitraires. Le projet ne cherche pas à protéger le propriétaire contre ses propres commandes et ne filtre pas les exécutables disponibles.

La sécurité opérationnelle repose principalement sur le contrôle de l'accès au tunnel et sur la confidentialité de la clé runtime. N'accordez l'accès au tunnel qu'à l'organisation Platform et à l'espace de travail ChatGPT voulus. Toute personne autorisée à appeler le MCP doit être considérée comme ayant un accès d'administration complet au PC.

Le dossier portable est modifiable par son propriétaire. Il n'est pas protégé par des ACL spéciales et aucune vérification récursive des ACL n'est exécutée au démarrage.

## Journaux et protocole

Les journaux de tunnel sont présentés avec heure locale, niveau, composant et durée. Le serveur Node.js écrit les diagnostics sur stderr ; stdout reste réservé au protocole MCP stdio.
