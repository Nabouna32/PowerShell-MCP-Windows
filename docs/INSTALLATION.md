# Installation et démarrage

Version : 1.2.1  
Dernière mise à jour : 2026-12-06 10:02:00 (Europe/Paris)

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
- Au démarrage : accès HTTPS sortant à l'API GitHub pour vérifier les Releases stables.
- Pendant une mise à jour : accès HTTPS aux assets GitHub et au registre npm pour préparer les dépendances.
- Pendant l'exécution du tunnel : accès HTTPS sortant à `api.openai.com:443`.
- Aucun port entrant ne doit être ouvert sur le PC.

## Installation initiale

1. Téléchargez l'archive ZIP de la dernière [Release officielle](https://github.com/Nabouna32/PowerShell-MCP-Windows/releases/latest) et extrayez-la dans le dossier souhaité. Vous pouvez aussi cloner le dépôt ou utiliser l'archive automatique « Source code » de GitHub ; cette dernière reste une archive des sources et ne contient pas la somme SHA-256 publiée avec une Release.
2. Dans les paramètres de l'organisation OpenAI, créez un nouveau tunnel et associez-le à l'espace de travail ChatGPT cible.
3. Vérifiez que le compte qui crée le tunnel dispose de Tunnels Read + Manage et que la clé runtime restreinte dispose de Tunnels Read + Use.
4. Ouvrez le dossier choisi et lancez `Setup.cmd`. Sélectionnez **Portable** pour exécuter le programme depuis ce dossier, ou **Program Files** pour en installer une copie classique.
5. Setup détecte le PowerShell compatible le plus récent dans un emplacement système de confiance, puis demande l'élévation UAC nécessaire. Le MCP conserve les privilèges administrateur dans les deux modes.
6. En mode Program Files, Setup copie les scripts, modules, serveur Node.js, manifestes, dépendances, lanceurs, client tunnel, profils, état et dossier temporaire dans `%ProgramFiles%\PowerShell-MCP-Windows` et applique les ACL protégées. En mode portable, ces éléments restent dans le dossier choisi et sont exécutés depuis celui-ci ; le dossier reste modifiable par son propriétaire.
7. Dans les deux modes, Node.js 22 ou supérieur doit être installé pour tous les utilisateurs sous Program Files, avec `npm.cmd` dans le même dossier. Setup installe les dépendances MCP dans le dossier d'exécution choisi avec `npm.cmd ci --ignore-scripts --no-audit --no-fund`.
8. Setup ne télécharge et n'installe aucune version PowerShell. Si aucun PowerShell 7 compatible n'est détecté dans un emplacement système de confiance, Windows PowerShell 5.1 est utilisé.
9. Le manifeste `scripts/component-versions.json` du dossier d'exécution sélectionne l'archive tunnel-client épinglée pour l'architecture Windows ; Setup vérifie son SHA-256 avant de copier le binaire. Le manifeste est protégé par les ACL en mode Program Files ; en mode portable, il est situé dans le dossier choisi.
10. Setup utilise `CONTROL_PLANE_TUNNEL_ID` si cette variable est définie, sinon il demande l'identifiant du tunnel. La clé runtime est toujours demandée dans une invite masquée.
11. La configuration et le secret sont stockés dans `%LOCALAPPDATA%\PowerShell-MCP-Windows` en mode Program Files, ou dans `.powershell-mcp-data` à l'intérieur du dossier portable. La clé reste protégée par DPAPI CurrentUser ; elle ne peut pas être transférée telle quelle vers un autre compte Windows ou une autre machine.
12. Le programme crée ou met à jour le profil local `powershell-recovery`, puis vérifie sa configuration avec `tunnel-client doctor`. À la fin, la fenêtre d'installation affiche le résultat et attend une touche avant de se fermer.

## Moteur PowerShell utilisé

- Le lanceur CMD utilise le chemin système explicite de Windows PowerShell 5.1 pour charger le script de confiance initiale. Celui-ci détecte le moteur compatible le plus récent dans un emplacement protégé, puis effectue un seul transfert vers ce moteur avec élévation UAC. Il n'y a pas de relancement intermédiaire pour changer de moteur.
- Après installation, les lanceurs redirigent vers les copies protégées de Setup et Start sous Program Files. Les scripts lancés avec élévation ne sont plus chargés depuis le dépôt de développement.
- Les commandes exécutées par powershell_execute utilisent le moteur compatible protégé le plus récent détecté au démarrage. Les préversions sont incluses dans ce classement ; une stable est préférée à une préversion de même version. Si aucun PowerShell 7 compatible n'est détecté, Windows PowerShell 5.1 est utilisé.
- La CI vérifie Windows PowerShell 5.1 et le PowerShell 7 installé sur le runner Windows. Les versions hors matrice CI ne sont pas garanties.
- Le champ powerShellExecutable des anciennes configurations est ignoré. Le moteur est redétecté à chaque démarrage.
- La détection examine séparément chaque source (PATH, dossiers d'installation et registre). Un emplacement inaccessible, une entrée invalide ou un exécutable qui échoue à la validation est signalé puis écarté ; les autres candidats restent examinés. Si aucun PowerShell 7 fiable ne subsiste, le passage à Windows PowerShell 5.1 est annoncé explicitement.
- Si l'invite UAC est refusée ou annulée, Setup/Start affichent un message français et retournent un code d'échec distinct (1223) ; aucun démarrage privilégié n'est présenté comme réussi.

## Démarrage

1. Double-cliquez sur `Start.cmd` dans le dossier portable, ou depuis le dépôt si vous avez choisi Program Files.
2. Le mode portable démarre depuis le dossier contenant `portable.json`. Depuis un dépôt sans marqueur portable, `Start.cmd` redirige vers l'installation Program Files lorsqu'elle existe. Le lanceur acquiert un verrou exclusif local ; si Setup ou une autre instance Start est déjà active sous ce profil Windows, le démarrage est refusé.
3. Le lanceur déchiffre la clé DPAPI dans le contexte Windows courant, vérifie la configuration et le profil, puis démarre `tunnel-client`.
4. Gardez la fenêtre ouverte pendant l'utilisation.

Pour arrêter le tunnel et le serveur MCP, utilisez `Ctrl+C` dans cette fenêtre. Le serveur n'est pas installé comme service Windows et ne démarre pas automatiquement au démarrage du PC.

## Mises à jour

À chaque lancement de `Start.cmd`, le runtime consulte la dernière Release stable du dépôt GitHub officiel et compare sa version à celle qui est installée.

- Si aucune version plus récente n'existe, le démarrage continue normalement.
- Si une version est disponible, Start affiche les deux versions et demande si vous souhaitez l'installer maintenant. Répondre non reporte la mise à jour et démarre la version actuelle.
- Si GitHub est inaccessible, Start affiche l'erreur et demande explicitement si vous souhaitez continuer sans vérification. Il ne masque pas cette panne.
- Si l'installation échoue, le programme tente un retour arrière des fichiers remplacés et demande explicitement si vous souhaitez continuer avec la version précédente. Si le retour arrière lui-même échoue, le démarrage est interrompu.

Lors d'une mise à jour acceptée, le programme télécharge l'archive de la Release et `SHA256SUMS.txt`, vérifie le tag, les assets attendus, l'empreinte SHA-256, la version du paquet et les chemins de l'archive. Il prépare les dépendances avec `npm ci --ignore-scripts`, puis remplace les fichiers applicatifs et le client tunnel épinglé par le manifeste de la Release. Les scripts ne sont pas exécutés depuis l'archive avant validation et extraction contrôlée.

La mise à jour conserve la configuration, le secret DPAPI, l'identifiant du tunnel, les profils et l'état local. Le runtime Program Files reste protégé par ses ACL après remplacement. Le mode portable conserve son dossier `.powershell-mcp-data`, ses profils et son état ; le dossier portable reste toutefois modifiable par son propriétaire.

### Première mise à jour depuis une ancienne installation

Les installations créées avant l'introduction du vérificateur ne peuvent pas le télécharger elles-mêmes : leur ancien Start ne connaît pas encore ce mécanisme.

- **Program Files :** téléchargez la Release officielle, extrayez-la, lancez son `Setup.cmd`, choisissez Program Files et confirmez la mise à jour initiale proposée. Le Setup de la Release est exécuté avec élévation, puis appelle le même updater transactionnel que Start après confirmation. Celui-ci remplace les fichiers applicatifs et tunnel-client sans lire ni réécrire la configuration locale ou le secret DPAPI : le tunnel ID et la clé sont donc conservés sans ressaisie.
- **Portable :** extrayez d'abord la Release officielle dans un dossier temporaire. Ouvrez ensuite son sous-dossier `PowerShell-MCP-Windows-VERSION` et copiez son contenu dans le dossier portable existant en acceptant le remplacement des fichiers. Ne copiez pas le sous-dossier versionné lui-même et ne supprimez pas `.powershell-mcp-data`. Le prochain Start disposera du vérificateur de mises à jour.

Pour cette première transition, utilisez uniquement une archive provenant des [Releases officielles](https://github.com/Nabouna32/PowerShell-MCP-Windows/releases), pas un clone de développement. La somme SHA-256 est publiée par le même dépôt GitHub que l'archive : elle détecte une corruption ou une altération par rapport à cette somme, mais ne protège pas contre la compromission du compte ou du dépôt propriétaire. Aucune signature payante ni aucun service payant n'est utilisé.

## Emplacements locaux

### Mode Program Files

Configuration et secret propres au compte Windows :

    %LOCALAPPDATA%\PowerShell-MCP-Windows\
    ├── config.json
    ├── runtime.lock
    └── secrets\control-plane-api-key.dpapi

Runtime applicatif protégé :

    %ProgramFiles%\PowerShell-MCP-Windows\
    ├── Setup.cmd
    ├── Start.cmd
    ├── bin\tunnel-client.exe
    ├── profiles\
    ├── state\
    ├── temp\
    ├── app\
    │   ├── node_modules\
    │   ├── package.json
    │   ├── package-lock.json
    │   └── src\
    └── scripts\

### Mode portable

Le code et les dépendances restent dans le dossier choisi :

    <dossier-portable>\
    ├── Setup.cmd
    ├── Start.cmd
    ├── portable.json
    ├── bin\tunnel-client.exe
    ├── profiles\
    ├── state\
    ├── temp\
    ├── node_modules\
    ├── src\
    ├── scripts\
    └── .powershell-mcp-data\
        ├── config.json
        ├── runtime.lock
        └── secrets\control-plane-api-key.dpapi

Le mode portable ne copie pas le programme dans Program Files et n'applique pas les ACL du mode classique. Le dossier et son contenu restent modifiables par l'utilisateur. La clé DPAPI CurrentUser ne peut être déchiffrée que par le compte Windows qui l'a créée ; déplacer le dossier vers un autre compte ou une autre machine nécessite de relancer Setup et de saisir une nouvelle clé.

Dans les deux modes, Node.js doit provenir d'une installation machine sous Program Files et les commandes MCP sont lancées avec élévation administrateur. Les profils et l'état du tunnel sont stockés dans le dossier d'exécution du mode choisi. Les données locales ne doivent pas être ajoutées au dépôt Git ni partagées dans une issue.

Le workflow quotidien peut proposer un nouveau manifeste tunnel-client par PR sans fusion automatique. Le runtime installé vérifie les Releases au démarrage et propose l'installation après confirmation ; le parcours et la première transition sont décrits dans la section « Mises à jour » ci-dessus.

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
