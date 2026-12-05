# Architecture et limites de confiance

Version : 1.0.8  
Dernière mise à jour : 2026-12-05 23:53:06 (Europe/Paris)

## Vue d'ensemble

Le projet relie un client MCP distant à un processus PowerShell local au moyen d'OpenAI Secure MCP Tunnel et du client officiel `tunnel-client`.

```text
PC Windows
┌──────────────────────────────────────────────────────────┐
│ Lanceur PowerShell (élévation UAC)                        │
│   └── tunnel-client (tunnel sortant sécurisé)             │
│         └── Serveur MCP Node.js (stdio)                   │
│               └── PowerShell 5.1 ou 7 (enfant)           │
└──────────────────────────────────────────────────────────┘
                         │
                         │ Secure MCP Tunnel
                         ▼
              Client MCP / espace de travail autorisé
```

Le serveur n'ouvre pas de port entrant sur le PC. Le tunnel, le serveur MCP et le serveur principal Nabouna-MCP utilisent des processus et des identifiants distincts.

## Cycle de vie

1. `Setup.cmd` lance un amorçage compatible Windows PowerShell 5.1 ; le script détecte le moteur le plus récent, puis relance Setup avec ce moteur et demande l'élévation UAC.
2. Le script installe les dépendances avec `npm.cmd` (jamais `npm.ps1`), détecte les installations PowerShell 7 dans le `PATH`, les emplacements Windows usuels et les entrées App Paths du registre, puis vérifie leur signature Microsoft et leur version. Il ne télécharge pas PowerShell. Si aucune version 7 compatible n'est détectée, Windows PowerShell 5.1 reste utilisé. Toute version PowerShell 7 ou ultérieure signée par Microsoft à partir de 7.0.0 reste acceptée, préversion comprise et même hors matrice CI.
3. Le script télécharge `tunnel-client`, vérifie son empreinte et crée le profil local.
4. La clé runtime est saisie sans écho, convertie en `SecureString`, puis protégée avec DPAPI CurrentUser. `config.json` ne contient pas de chemin de moteur PowerShell.
5. `Setup.cmd` détient un verrou exclusif sur `%LOCALAPPDATA%\PowerShell-MCP-Windows\runtime.lock` pendant toute l'installation ; `Start.cmd` utilise le même verrou pendant toute la durée du tunnel.
6. `Start.cmd` utilise le même amorçage court, puis relance Start avec le moteur PowerShell compatible le plus récent avant l'élévation UAC.
7. Le script déchiffre la clé pour le processus `tunnel-client`, redétecte le moteur PowerShell compatible le plus récent et définit `POWERSHELL_MCP_EXECUTABLE`. Les préversions sont acceptées et comparées à leur version complète ; une stable est préférée à une préversion de même numéro. Le client lance ensuite le serveur MCP Node.js en stdio. Si le lanceur est interrompu avant la fin normale du client, le module demande l'arrêt de son arbre de processus avant de libérer le verrou local.
8. Le serveur MCP retire `CONTROL_PLANE_API_KEY` de son environnement avant de traiter les appels.
9. Lorsqu'un outil est appelé, le serveur lance le binaire indiqué par `POWERSHELL_MCP_EXECUTABLE`. La clé runtime ne doit pas être héritée par ce processus.

## Moteur PowerShell

Windows PowerShell 5.1 n'est utilisé que si aucune installation PowerShell 7 compatible n'est détectée. Si PowerShell 7 est présent, Setup et Start s'exécutent avec la version signée Microsoft la plus récente compatible. Toute version PowerShell 7 ou ultérieure signée par Microsoft et au moins égale à 7.0.0 est acceptée, préversion comprise. Les versions hors matrice CI ne sont pas garanties.

Le moteur est redétecté à chaque démarrage et transmis au serveur Node.js par `POWERSHELL_MCP_EXECUTABLE`. Les anciennes configurations contenant `powerShellExecutable` continuent d'être lues pour le tunnel, mais ce champ historique est ignoré pour la sélection du moteur.

Les versions 7 téléchargées par Setup sont extraites dans le dossier local du projet et ne modifient pas les installations MSI, Microsoft Update ou winget. Les installations existantes sont examinées depuis leur chemin d'origine ; parmi elles, la plus récente qui respecte le minimum et la signature Microsoft est présélectionnée. Setup n'installe pas une version épinglée plus ancienne lorsqu'une version supérieure est déjà détectée. La matrice CI indique les versions testées ; elle ne constitue pas une liste blanche.

## Présentation et journaux\n\nLes sorties du client tunnel sont capturées séparément, puis rendues avec l'heure locale `HH:mm:ss`, un niveau coloré (INFO, WARN, ERROR, DEBUG), un composant et les détails utiles. Le serveur Node.js émet ses événements structurés sur `stderr`. Le flux `stdout` reste exclusivement réservé au protocole MCP stdio. Les messages sont expurgés des valeurs de secrets reconnues avant affichage.\n\n## Verrouillage local

Le fichier `runtime.lock` est ouvert avec `FileShare.None` : un seul processus `Setup.cmd` ou `Start.cmd` du même profil Windows peut le détenir. Cela évite les installations concurrentes et les doubles démarrages accidentels. Le fichier reste vide et le système libère le verrou à la fermeture du processus.

Ce verrou est local au profil Windows ; il ne coordonne pas plusieurs comptes Windows ou plusieurs machines. Chaque installation indépendante doit donc utiliser son propre tunnel ID.

## Frontières de sécurité

### Privilèges Windows

Les scripts PowerShell s'exécutent avec le jeton du processus MCP. Comme le lanceur démarre le tunnel avec élévation UAC, les commandes exécutées via `powershell_execute` disposent des privilèges administrateur.

Il n'existe volontairement aucune liste blanche de commandes. Toute personne pouvant appeler l'outil doit être considérée comme ayant un accès d'administration complet à la machine.

### Accès au tunnel

Le contrôle d'accès dépend de l'association du tunnel à l'organisation Platform et au workspace ChatGPT cible, ainsi que des permissions attribuées aux principaux. Créer ou modifier un tunnel nécessite Tunnels Read + Manage ; l'exécution avec la clé runtime nécessite Tunnels Read + Use. L'accès aux serveurs MCP personnalisés dans ChatGPT est un contrôle distinct. Une mauvaise association ou un partage trop large du tunnel élargit directement l'accès à la machine.

Le client de tunnel a besoin d'un accès HTTPS sortant vers `api.openai.com:443` ; aucun port entrant n'est requis.

Ne publiez jamais ce serveur sur un endpoint HTTP public non authentifié et ne partagez pas son accès avec des utilisateurs non fiables.

### Protection des secrets

- La clé runtime est stockée hors du dépôt, protégée par DPAPI CurrentUser.
- La clé est fournie au processus de tunnel par la variable `CONTROL_PLANE_API_KEY`, jamais dans ses arguments.
- Le serveur MCP supprime cette variable de son propre environnement avant d'accepter des appels.
- Les processus PowerShell enfants ne doivent pas recevoir cette clé.
- Les fichiers locaux, les secrets et les journaux sensibles ne doivent jamais être ajoutés au dépôt.

DPAPI CurrentUser lie le secret au compte Windows courant ; ce mécanisme n'est pas un coffre-fort multi-utilisateur et ne protège pas contre un code malveillant exécuté avec les mêmes privilèges.

## Contrat de l'outil

Le serveur expose `powershell_execute` avec :

- `script` : script PowerShell non vide ;
- `workingDirectory` : répertoire de travail facultatif ;
- `timeoutSeconds` : entier de 1 à 100, valeur par défaut 90.

La sortie standard et la sortie d'erreur sont capturées avec une limite combinée de 4 Mio par appel. En cas de timeout ou de dépassement de cette limite, le serveur demande l'arrêt de l'arbre de processus PowerShell. Si le système ne confirme pas cet arrêt, l'appel échoue explicitement après un délai borné et indique que le processus peut encore être actif.

Le protocole MCP utilise stdout. Les messages de diagnostic du serveur doivent rester sur stderr.
