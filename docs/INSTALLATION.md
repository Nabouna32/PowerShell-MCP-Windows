# Installation et démarrage

Version : 1.1.8  
Dernière mise à jour : 2026-12-06 08:05:00 (Europe/Paris)

Ce guide décrit l'installation sur un PC Windows. Il complète le [README](../README.md).

## Prérequis

- Windows 10 ou 11, x64 ou ARM64.
- Windows PowerShell 5.1, inclus dans Windows 10/11, comme moteur de compatibilité si aucun PowerShell 7 compatible n'est installé.
- PowerShell 7 est automatiquement préféré lorsqu'il est disponible. Toute version PowerShell 7 ou ultérieure dont la signature Authenticode est valide, dont l'attribut d'organisation `O` du certificat signataire est exactement `Microsoft Corporation` et dont la version est au moins 7.0.0 est acceptée, préversion comprise. Les versions absentes de la matrice CI ne sont pas garanties. Une préversion est utilisable mais peut contenir des régressions.
- Node.js 22 ou supérieur installé pour tous les utilisateurs sous Program Files, avec npm.cmd dans le même dossier. Une installation Node.js limitée au profil utilisateur n'est pas acceptée pour l'exécution élevée.
- Un compte Windows autorisé à accepter l'élévation UAC.
- Un tunnel OpenAI dédié à ce serveur, associé à l'organisation Platform et à l'espace de travail ChatGPT cible.
- Une clé runtime disposant des droits Tunnels Read + Use sur ce tunnel. La création ou la modification du tunnel nécessite Tunnels Read + Manage.

Le tunnel doit être distinct de celui de Nabouna-MCP ou de tout autre serveur. Cette séparation permet de redémarrer ou d'arrêter chaque serveur indépendamment.

Consultez le [guide officiel Secure MCP Tunnel](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels), le [guide des permissions OpenAI](https://github.com/openai/tunnel-client/blob/master/docs/permissions.md) et le [dépôt du client officiel](https://github.com/openai/tunnel-client). Les permissions Platform et l'autorisation du workspace ChatGPT sont deux contrôles distincts : le tunnel doit être associé au workspace qui doit le proposer.

## Réseau nécessaire

- Pendant l'installation : accès HTTPS sortant à GitHub (API et releases) et au registre npm.
- Pendant l'exécution : accès HTTPS sortant à `api.openai.com:443`.
- Aucun port entrant ne doit être ouvert sur le PC.

## Installation initiale

1. Clonez le dépôt dans un dossier local.
2. Dans les paramètres de l'organisation OpenAI, créez un nouveau tunnel et associez-le à l'espace de travail ChatGPT cible.
3. Vérifiez que le compte qui crée le tunnel dispose de Tunnels Read + Manage et que la clé runtime restreinte dispose de Tunnels Read + Use.
4. Ouvrez le dossier du dépôt et lancez Setup.cmd.
5. Le premier lancement démarre sans élévation, détecte le PowerShell compatible le plus récent dans un emplacement protégé, puis demande une seule élévation UAC avec ce moteur. En acceptant l'UAC, vous accordez votre confiance au dépôt officiel cloné pour cette première installation. Cette confiance n'est pas une signature cryptographique indépendante et ne protège pas contre une compromission préalable du dépôt ou du compte GitHub.
6. Setup copie les scripts, modules, serveur Node.js, manifestes et dépendances, lanceurs, client tunnel, profils, état et dossier temporaire du tunnel dans %ProgramFiles%\PowerShell-MCP-Windows. Les permissions sont réglées pour que SYSTEM et Administrateurs puissent modifier le runtime, tandis que les utilisateurs ordinaires disposent uniquement de lecture/exécution.
7. Le programme sélectionne Node.js 22 ou supérieur depuis une installation machine sous Program Files, vérifie les permissions de node.exe et de npm.cmd, puis exécute `npm.cmd ci --ignore-scripts --no-audit --no-fund` dans le dossier applicatif protégé. La CI bloque l'ajout de hooks d'installation aux dépendances ou au projet. Les installations Node.js du profil utilisateur sont rejetées.
8. Il ne télécharge et n'installe aucune version PowerShell. Si aucun PowerShell 7 compatible et protégé n'est détecté, Windows PowerShell 5.1 est utilisé.
9. Il copie le manifeste `scripts/component-versions.json` sous Program Files, puis lit uniquement cette copie protégée pour sélectionner l'archive tunnel-client épinglée pour l'architecture Windows et vérifier son SHA-256 avant toute copie. Il ne consulte pas la release « latest » et n'utilise pas le digest de l'API comme empreinte de confiance.
10. Il utilise CONTROL_PLANE_TUNNEL_ID si cette variable est définie, sinon il demande l'identifiant du tunnel. La clé runtime est toujours demandée dans une invite masquée ; elle n'est jamais affichée en clair.
11. La clé runtime est protégée avec DPAPI .NET en portée CurrentUser. La configuration et le secret restent hors du dépôt, dans le profil Windows courant. La configuration mémorise le chemin du Node.js utilisé pour vérifier la commande MCP du profil.
12. Le programme crée ou met à jour le profil local powershell-recovery, puis vérifie sa configuration avec tunnel-client doctor. À la fin, la fenêtre d'installation affiche le résultat et attend une touche avant de se fermer.

## Moteur PowerShell utilisé

- Le lanceur CMD utilise le chemin système explicite de Windows PowerShell 5.1 pour charger le script de confiance initiale. Celui-ci détecte le moteur compatible le plus récent dans un emplacement protégé, puis effectue un seul transfert vers ce moteur avec élévation UAC. Il n'y a pas de relancement intermédiaire pour changer de moteur.
- Après installation, les lanceurs redirigent vers les copies protégées de Setup et Start sous Program Files. Les scripts lancés avec élévation ne sont plus chargés depuis le dépôt de développement.
- Les commandes exécutées par powershell_execute utilisent le moteur compatible protégé le plus récent détecté au démarrage. Les préversions sont incluses dans ce classement ; une stable est préférée à une préversion de même version. Si aucun PowerShell 7 compatible n'est détecté, Windows PowerShell 5.1 est utilisé.
- La CI vérifie Windows PowerShell 5.1 et le PowerShell 7 installé sur le runner Windows. Les versions hors matrice CI ne sont pas garanties.
- Le champ powerShellExecutable des anciennes configurations est ignoré. Le moteur est redétecté à chaque démarrage.
- La détection examine séparément chaque source (PATH, dossiers d'installation et registre). Un emplacement inaccessible, une entrée invalide ou un exécutable qui échoue à la validation est signalé puis écarté ; les autres candidats restent examinés. Si aucun PowerShell 7 fiable ne subsiste, le passage à Windows PowerShell 5.1 est annoncé explicitement.
- Si l'invite UAC est refusée ou annulée, Setup/Start affichent un message français et retournent un code d'échec distinct (1223) ; aucun démarrage privilégié n'est présenté comme réussi.

## Démarrage

1. Double-cliquez sur `Start.cmd`.
2. Acceptez l'élévation UAC si elle est demandée. Le lanceur acquiert un verrou exclusif local ; si `Setup.cmd` ou une autre instance de `Start.cmd` est déjà active sous ce profil Windows, le démarrage est refusé avec un message explicite.
3. Le lanceur déchiffre la clé DPAPI dans le contexte Windows courant, vérifie la configuration et le profil, puis démarre `tunnel-client`.
4. Gardez la fenêtre ouverte pendant l'utilisation.

Pour arrêter le tunnel et le serveur MCP, utilisez `Ctrl+C` dans cette fenêtre. Le serveur n'est pas installé comme service Windows et ne démarre pas automatiquement au démarrage du PC.

## Emplacements locaux

Les données locales sont stockées dans :

    %LOCALAPPDATA%\PowerShell-MCP-Windows\
    ├── config.json
    ├── runtime.lock
    └── secrets\control-plane-api-key.dpapi

Le runtime applicatif est installé dans :

    %ProgramFiles%\PowerShell-MCP-Windows\
    ├── Setup.cmd
    ├── Start.cmd
    ├── bin\tunnel-client.exe
    ├── profiles\
    ├── state\
    ├── profiles\
    ├── state\
    ├── temp\
    ├── app\
    │   ├── .npm-cache\
    │   ├── .npmrc
    │   ├── node_modules\
    │   ├── package.json
    │   ├── package-lock.json
    │   └── src\
    └── scripts\

Le dossier LocalAppData ne contient plus le binaire tunnel ni le code exécuté avec élévation. Le runtime applicatif, les dépendances Node.js, le client tunnel, ses profils/états, son dossier temporaire et les scripts sont conservés sous Program Files et protégés par ACL. Le cache et la configuration npm sont également placés dans l'application protégée. Les téléchargements Setup utilisent un sous-dossier temporaire unique sous ce runtime, jamais le dossier temporaire utilisateur. Le programme copie uniquement l'entrée `tunnel-client.exe` de l'archive ZIP, vérifie son SHA-256 puis revérifie le fichier après déplacement dans le dossier protégé. Le workflow quotidien peut proposer un nouveau manifeste par PR, mais ne modifie pas le runtime du PC. Le mécanisme permettant au Setup déjà installé de recevoir ce nouveau manifeste est encore soumis à l'arbitrage de l'issue #39. Le fichier runtime.lock dans LocalAppData reste un fichier vide utilisé pour détenir un verrou exclusif pendant l'installation ou l'exécution ; il est libéré automatiquement à la fermeture du processus. Ne le supprimez pas pendant que Setup.cmd ou Start.cmd est actif.

Le fichier DPAPI ne peut être déchiffré que par le compte Windows qui l'a créé. Ne le copiez pas vers un autre compte ou une autre machine. Le dossier local ne doit pas être ajouté au dépôt Git ni partagé dans une issue.

Les fichiers exécutables et scripts privilégiés sont installés sous %ProgramFiles%\PowerShell-MCP-Windows. Les lanceurs du dépôt délèguent vers les copies protégées après la première installation. Le compte courant ne doit pas pouvoir modifier ce runtime sans élévation.

## Variable d'environnement facultative

- `CONTROL_PLANE_TUNNEL_ID` : permet de fournir l'identifiant du tunnel à l'installation sans le saisir à l'invite.

La clé runtime est toujours demandée dans l'invite masquée. Ne la placez pas dans une variable d'environnement persistante, une commande, un fichier versionné ou une capture. Elle n'est pas une clé API de modèle et ne doit jamais être communiquée dans le chat, une issue ou une demande de fusion.

## Vérification et dépannage

Le lanceur affiche les diagnostics de `tunnel-client` sous forme structurée et colorée : heure locale, niveau, composant, message et durée lorsqu'elle est disponible. Pour demander un diagnostic détaillé :

```powershell
$env:TUNNEL_CLIENT_PROFILE_DIR = "$env:ProgramFiles\PowerShell-MCP-Windows\profiles"
$env:TUNNEL_CLIENT_STATE_DIR = "$env:ProgramFiles\PowerShell-MCP-Windows\state"
$env:TUNNEL_CLIENT_PROFILE_DIR = "$env:ProgramFiles\PowerShell-MCP-Windows\profiles"
$env:TUNNEL_CLIENT_STATE_DIR = "$env:ProgramFiles\PowerShell-MCP-Windows\state"
& "$env:ProgramFiles\PowerShell-MCP-Windows\bin\tunnel-client.exe" doctor --profile powershell-recovery --explain
```

Si le tunnel n'est pas visible dans le client MCP :

- vérifiez que le tunnel créé est bien celui configuré dans ce serveur ;
- vérifiez que le tunnel est associé à l'espace de travail ChatGPT cible, et pas seulement à l'organisation Platform ;
- vérifiez que le compte qui crée le tunnel dispose de Tunnels Read + Manage et que la clé runtime dispose de Tunnels Read + Use ;
- vérifiez que la fenêtre `Start.cmd` est toujours ouverte.

Si le verrou exclusif ne peut pas être acquis, fermez toute fenêtre `Setup.cmd` ou `Start.cmd` encore active sous ce compte Windows, puis réessayez. Ne supprimez pas le fichier `runtime.lock` pendant qu'un processus peut encore le détenir.

Si la clé DPAPI ne peut plus être déchiffrée, relancez `Setup.cmd` pour enregistrer une nouvelle clé runtime autorisée et recréer la configuration ; ne tentez pas de modifier le fichier chiffré manuellement.

En cas de problème, consultez [Obtenir de l'aide](../SUPPORT.md). Expurgez les identifiants et les données privées de tout journal partagé.
