# Installation et démarrage

Version : 1.0.9  
Dernière mise à jour : 2026-12-05 23:53:06 (Europe/Paris)

Ce guide décrit l'installation sur un PC Windows. Il complète le [README](../README.md).

## Prérequis

- Windows 10 ou 11, x64 ou ARM64.
- Windows PowerShell 5.1, inclus dans Windows 10/11, comme moteur de compatibilité si aucun PowerShell 7 compatible n'est installé.
- PowerShell 7 est automatiquement préféré lorsqu'il est disponible. Toute version PowerShell 7 ou ultérieure signée par Microsoft et dont la version est au moins 7.0.0 est acceptée, préversion comprise. Les versions absentes de la matrice CI ne sont pas garanties. Une préversion est utilisable mais peut contenir des régressions.
- Node.js 22 ou supérieur ; `node.exe` et `npm` doivent être accessibles dans le `PATH`.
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

1. Clonez le dépôt dans un dossier local :

   ```powershell
   git clone https://github.com/Nabouna32/PowerShell-MCP-Windows.git
   Set-Location PowerShell-MCP-Windows
   ```
2. Dans les paramètres de l'organisation OpenAI, créez un nouveau tunnel : [Paramètres des tunnels](https://platform.openai.com/settings/organization/tunnels). Associez-le aussi à l'espace de travail ChatGPT cible.
3. Vérifiez que le compte qui crée le tunnel dispose de Tunnels Read + Manage et que la clé runtime restreinte dispose de Tunnels Read + Use.
4. Ouvrez le dossier du dépôt et lancez `Setup.cmd`.
5. Acceptez l'élévation UAC. L'installation s'exécute dans la fenêtre PowerShell élevée ; cette fenêtre reste ouverte à la fin et attend une touche. Le lanceur transmet ensuite son code de sortie.
6. Le programme vérifie Node.js, puis installe les dépendances verrouillées en appelant directement `npm.cmd ci`. Il n'exécute jamais le wrapper `npm.ps1`, qui peut terminer le processus PowerShell appelant.
7. Le lanceur d'amorçage détecte les installations PowerShell 7 accessibles dans le `PATH`, les emplacements Windows usuels et les entrées App Paths du registre. Il vérifie la signature Microsoft et la version, puis relance immédiatement Setup avec le moteur compatible le plus récent. La fenêtre de travail et l'affichage utilisent donc ce même moteur. Il ne télécharge et n'installe aucune version PowerShell. Si aucune version 7 compatible n'est détectée, Windows PowerShell 5.1 reste le moteur utilisé.
8. Il télécharge la dernière version Windows officielle de `tunnel-client` depuis les releases OpenAI et vérifie l'empreinte SHA-256 fournie par les métadonnées de release.
9. Il utilise `CONTROL_PLANE_TUNNEL_ID` si cette variable est définie, sinon il demande l'identifiant du tunnel. La clé runtime est toujours demandée dans une invite masquée ; elle n'est jamais affichée en clair.
10. La clé runtime est protégée avec DPAPI .NET en portée `CurrentUser`. La configuration et le secret sont enregistrés hors du dépôt, dans le profil Windows courant. Le fichier `config.json` contient uniquement le tunnel, le profil et la date de mise à jour ; il ne fige pas le moteur PowerShell.
11. Le programme crée ou met à jour le profil local `powershell-recovery`, puis vérifie sa configuration avec `tunnel-client doctor`.
12. À la fin, la fenêtre PowerShell qui a réellement exécuté l'installation affiche le résultat et attend une touche avant de se fermer. Le code de sortie du programme d'installation est conservé.

En cas d'erreur, l'installation s'arrête avec un message explicite. Corrigez la cause indiquée avant de relancer `Setup.cmd`.

## Moteur PowerShell utilisé

- Setup et Start commencent par un très court amorçage compatible Windows PowerShell 5.1, puis se relancent automatiquement avec le moteur PowerShell compatible le plus récent. L'élévation UAC est effectuée avec ce moteur sélectionné.
- Les commandes exécutées par `powershell_execute` utilisent le même moteur détecté au démarrage. Les préversions sont incluses dans ce classement ; une stable est préférée à une préversion de même version. Si aucune version 7 compatible n'est détectée, Windows PowerShell 5.1 est utilisé.
- La CI vérifie Windows PowerShell 5.1 et le PowerShell 7 installé sur le runner Windows. Les versions 7.0.0, 7.6.6 et 7.7.0 ont été testées historiquement ; la matrice actuelle ne les épingle plus individuellement.
- Le champ `powerShellExecutable` des anciennes configurations est ignoré. Le moteur est redétecté à chaque démarrage ; une mise à jour, une installation ou une désinstallation de PowerShell est donc prise en compte sans relancer Setup.
- Le choix PowerShell 7 est facultatif et aucune version PowerShell n'est téléchargée par Setup. Si plusieurs installations sont détectées, la version compatible la plus récente est utilisée, préversion comprise. Une stable est préférée à une préversion portant le même numéro de version.
## Démarrage

1. Double-cliquez sur `Start.cmd`.
2. Acceptez l'élévation UAC si elle est demandée. Le lanceur acquiert un verrou exclusif local ; si `Setup.cmd` ou une autre instance de `Start.cmd` est déjà active sous ce profil Windows, le démarrage est refusé avec un message explicite.
3. Le lanceur déchiffre la clé DPAPI dans le contexte Windows courant, vérifie la configuration et le profil, puis démarre `tunnel-client`.
4. Gardez la fenêtre ouverte pendant l'utilisation.

Pour arrêter le tunnel et le serveur MCP, utilisez `Ctrl+C` dans cette fenêtre. Le serveur n'est pas installé comme service Windows et ne démarre pas automatiquement au démarrage du PC.

## Emplacements locaux

Les données locales sont stockées dans :

```text
%LOCALAPPDATA%\PowerShell-MCP-Windows\
├── bin\tunnel-client.exe
├── config.json
├── runtime.lock
└── secrets\control-plane-api-key.dpapi
```

Le fichier `runtime.lock` est un fichier vide utilisé pour détenir un verrou exclusif pendant l'installation ou l'exécution ; il est libéré automatiquement à la fermeture du processus. Ne le supprimez pas pendant que `Setup.cmd` ou `Start.cmd` est actif.

Le fichier DPAPI ne peut être déchiffré que par le compte Windows qui l'a créé. Ne le copiez pas vers un autre compte ou une autre machine. Le dossier local ne doit pas être ajouté au dépôt Git ni partagé dans une issue.

## Variable d'environnement facultative

- `CONTROL_PLANE_TUNNEL_ID` : permet de fournir l'identifiant du tunnel à l'installation sans le saisir à l'invite.

La clé runtime est toujours demandée dans l'invite masquée. Ne la placez pas dans une variable d'environnement persistante, une commande, un fichier versionné ou une capture. Elle n'est pas une clé API de modèle et ne doit jamais être communiquée dans le chat, une issue ou une demande de fusion.

## Vérification et dépannage

Le lanceur affiche les diagnostics de `tunnel-client` sous forme structurée et colorée : heure locale, niveau, composant, message et durée lorsqu'elle est disponible. Pour demander un diagnostic détaillé :

```powershell
& "$env:LOCALAPPDATA\PowerShell-MCP-Windows\bin\tunnel-client.exe" doctor --profile powershell-recovery --explain
```

Si le tunnel n'est pas visible dans le client MCP :

- vérifiez que le tunnel créé est bien celui configuré dans ce serveur ;
- vérifiez que le tunnel est associé à l'espace de travail ChatGPT cible, et pas seulement à l'organisation Platform ;
- vérifiez que le compte qui crée le tunnel dispose de Tunnels Read + Manage et que la clé runtime dispose de Tunnels Read + Use ;
- vérifiez que la fenêtre `Start.cmd` est toujours ouverte.

Si le verrou exclusif ne peut pas être acquis, fermez toute fenêtre `Setup.cmd` ou `Start.cmd` encore active sous ce compte Windows, puis réessayez. Ne supprimez pas le fichier `runtime.lock` pendant qu'un processus peut encore le détenir.

Si la clé DPAPI ne peut plus être déchiffrée, relancez `Setup.cmd` pour enregistrer une nouvelle clé runtime autorisée et recréer la configuration ; ne tentez pas de modifier le fichier chiffré manuellement.

En cas de problème, consultez [Obtenir de l'aide](../SUPPORT.md). Expurgez les identifiants et les données privées de tout journal partagé.
