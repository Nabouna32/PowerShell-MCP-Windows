# Installation et utilisation

Le programme reste dans le dossier où l'archive est extraite. Il n'y a plus d'installateur Program Files ni de copie du runtime dans un emplacement système.

## Prérequis

- Windows 10 ou 11.
- Un moteur PowerShell accessible depuis PATH. pwsh.exe est utilisé s'il est disponible ; sinon le Windows PowerShell fourni avec Windows sert de solution de repli.
- Pour choisir un moteur précis ou portable, définissez facultativement POWERSHELL_MCP_EXECUTABLE avec son chemin complet avant de lancer Setup/Start.
- Node.js 22 ou supérieur avec node.exe et npm.cmd accessibles depuis PATH. Une installation utilisateur ou portable convient.
- Un tunnel OpenAI dédié et une clé runtime disposant de Tunnels Read + Use.
- Un compte Windows autorisé à accepter l'élévation UAC.

Aucune signature Microsoft n'est exigée pour PowerShell. Aucun emplacement particulier n'est exigé pour PowerShell ou Node.js.

## Télécharger et configurer

1. Téléchargez l'archive ZIP de la dernière Release officielle.
2. Extrayez tout le contenu dans le dossier souhaité : profil utilisateur, autre disque, dossier de développement ou chemin contenant des espaces.
3. Depuis ce dossier, lancez Setup.cmd. Le script utilise PowerShell depuis PATH ou POWERSHELL_MCP_EXECUTABLE.
4. Acceptez l'élévation UAC : le MCP exécute volontairement les commandes avec les droits du processus.
5. Saisissez l'identifiant du tunnel si CONTROL_PLANE_TUNNEL_ID n'est pas déjà défini, puis la clé runtime dans l'invite masquée.
6. Setup installe les dépendances Node dans le dossier extrait, télécharge le client tunnel correspondant à l'architecture Windows et crée le profil local.
7. À la fin, lancez Start.cmd depuis ce même dossier.

Pour utiliser un PowerShell portable, vous pouvez soit ajouter son dossier au PATH, soit définir POWERSHELL_MCP_EXECUTABLE avec le chemin complet vers son exécutable. Il n'y a aucune vérification de signature ou de dossier.

## Structure du dossier

Après Setup, les fichiers locaux ressemblent à ceci :

    <dossier-choisi>/
    ├── Setup.cmd
    ├── Start.cmd
    ├── package.json
    ├── package-lock.json
    ├── node_modules/
    ├── src/
    ├── scripts/
    ├── bin/
    │   └── tunnel-client.exe
    ├── profiles/
    ├── state/
    ├── temp/
    └── .powershell-mcp-data/
        ├── config.json
        ├── runtime.lock
        └── secrets/
            └── control-plane-api-key.dpapi

Le dossier .powershell-mcp-data contient la configuration locale et le secret DPAPI. Il est ignoré par Git. Ne le supprimez pas si vous souhaitez conserver la configuration du tunnel.

## Démarrer et arrêter

- Lancez Start.cmd depuis le dossier extrait.
- Gardez la fenêtre ouverte : elle héberge le tunnel et le serveur MCP.
- Ctrl+C arrête le tunnel et le serveur.
- Si le démarrage échoue, la fenêtre reste disponible pour afficher le message d'erreur ; vérifiez Node.js, PowerShell, le tunnel ID et la clé runtime.

Le programme ne crée pas de service Windows et n'ouvre aucun port entrant.

## Mises à jour

Au démarrage, le programme consulte les Releases stables du dépôt. Lorsqu'une version plus récente est disponible, il demande confirmation avant de la télécharger. Si GitHub est indisponible ou si la vérification échoue, le démarrage continue avec la version installée sans demander de confirmation supplémentaire. Les fichiers applicatifs et le client tunnel sont remplacés dans le dossier extrait ; la configuration, le secret DPAPI, les profils et l'état local sont conservés. Un retour arrière est tenté si le remplacement échoue.

Le SHA-256 publié avec une archive permet de détecter une corruption par rapport à la somme annoncée. Comme l'archive et la somme proviennent du même dépôt GitHub, cela ne protège pas contre une compromission du compte ou du dépôt propriétaire.

## Secrets et privilèges

- La clé runtime est saisie sans écho et protégée par DPAPI CurrentUser.
- Le secret n'est ni écrit dans le dépôt, ni affiché, ni ajouté aux arguments de processus.
- Le serveur retire CONTROL_PLANE_API_KEY de son environnement avant de lancer les commandes PowerShell.
- Le tunnel est associé à un espace de travail autorisé ; n'accordez pas l'accès à des personnes non fiables.
- Aucune liste blanche de commandes n'est appliquée. Toute personne pouvant appeler le MCP doit être considérée comme autorisée à administrer le PC.

La distribution portable est volontairement modifiable par son propriétaire. C'est un choix de simplicité et de liberté, pas un environnement isolé.

## Variables facultatives

- POWERSHELL_MCP_EXECUTABLE : chemin complet vers le moteur PowerShell à utiliser.
- CONTROL_PLANE_TUNNEL_ID : identifiant du tunnel pour éviter la saisie interactive.

La clé runtime reste demandée dans l'invite masquée ; ne la placez pas dans une variable persistante, un fichier versionné ou une commande.

## Dépannage

- Node.js introuvable : vérifiez que node.exe et npm.cmd sont accessibles dans PATH, puis relancez Setup.cmd.
- PowerShell introuvable : ajoutez pwsh.exe ou powershell.exe à PATH, ou définissez POWERSHELL_MCP_EXECUTABLE.
- Configuration absente : relancez Setup.cmd depuis le dossier extrait.
- Clé DPAPI illisible : DPAPI CurrentUser est liée au compte Windows qui l'a créée. Relancez Setup sous le compte d'origine ou configurez une nouvelle clé.
- Tunnel inaccessible : vérifiez le tunnel ID, les permissions Tunnels Read + Use et l'association à l'espace de travail ChatGPT cible.

Pour les détails techniques, voir Architecture et Tests.
