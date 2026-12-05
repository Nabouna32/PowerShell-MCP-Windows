# Architecture et limites de confiance

Version : 1.0.2  
Dernière mise à jour : 2026-12-05 16:16:01 (Europe/Paris)

## Vue d'ensemble

Le projet relie un client MCP distant à un processus PowerShell local au moyen d'OpenAI Secure MCP Tunnel et du client officiel `tunnel-client`.

```text
PC Windows
┌──────────────────────────────────────────────────────────┐
│ Lanceur PowerShell (élévation UAC)                        │
│   └── tunnel-client (tunnel sortant sécurisé)             │
│         └── Serveur MCP Node.js (transport stdio)          │
│               └── powershell.exe (processus enfant)        │
└──────────────────────────────────────────────────────────┘
                         │
                         │ Secure MCP Tunnel
                         ▼
              Client MCP / espace de travail autorisé
```

Le serveur n'ouvre pas de port entrant sur le PC. Le tunnel, le serveur MCP et le serveur principal Nabouna-MCP utilisent des processus et des identifiants distincts.

## Cycle de vie

1. `Setup.cmd` lance le script d'installation et demande l'élévation UAC.
2. Le script installe les dépendances, télécharge `tunnel-client`, vérifie son empreinte et crée le profil local.
3. La clé runtime est saisie sans écho, convertie en `SecureString`, puis protégée avec DPAPI CurrentUser.
4. `Setup.cmd` détient un verrou exclusif sur `%LOCALAPPDATA%\PowerShell-MCP-Windows\runtime.lock` pendant toute l'installation ; `Start.cmd` utilise le même verrou pendant toute la durée du tunnel.
5. `Start.cmd` lance le script de démarrage avec élévation.
6. Le script déchiffre la clé pour le processus `tunnel-client`, qui lance le serveur MCP Node.js en stdio. Si le lanceur est interrompu avant la fin normale du client, le module demande l'arrêt de son arbre de processus avant de libérer le verrou local.
7. Le serveur MCP retire `CONTROL_PLANE_API_KEY` de son environnement avant de traiter les appels.
8. Lorsqu'un outil est appelé, le serveur lance un processus `powershell.exe` enfant. La clé runtime ne doit pas être héritée par ce processus.

## Verrouillage local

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
