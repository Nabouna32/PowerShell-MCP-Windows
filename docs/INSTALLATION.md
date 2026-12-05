# Installation et démarrage

Version : 1.0.3  
Dernière mise à jour : 2026-12-05 21:42:05 (Europe/Paris)

Ce guide décrit l'installation sur un PC Windows. Il complète le [README](../README.md).

## Prérequis

- Windows 10 ou 11, x64 ou ARM64.
- PowerShell 5.1 ou supérieur.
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
6. Le programme vérifie Node.js, puis installe les dépendances verrouillées avec `npm ci`.
7. Il télécharge la dernière version Windows officielle de `tunnel-client` depuis les releases OpenAI et vérifie l'empreinte SHA-256 fournie par les métadonnées de release.
8. Il utilise `CONTROL_PLANE_TUNNEL_ID` si cette variable est définie, sinon il demande l'identifiant du tunnel. La clé runtime est toujours demandée dans une invite masquée ; elle n'est jamais affichée en clair.
9. La clé runtime est protégée avec DPAPI .NET en portée `CurrentUser`. La configuration et le secret sont enregistrés hors du dépôt, dans le profil Windows courant.
10. Le programme crée le profil local `powershell-recovery`, puis vérifie sa configuration avec `tunnel-client doctor`.
11. À la fin, la fenêtre PowerShell qui a réellement exécuté l'installation affiche le résultat et attend une touche avant de se fermer. Cela évite de perdre les diagnostics dans la fenêtre élevée ouverte par l'UAC. Le code de sortie du programme d'installation est conservé.

En cas d'erreur, l'installation s'arrête avec un message explicite. Corrigez la cause indiquée avant de relancer `Setup.cmd`.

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

Le lanceur affiche les diagnostics de `tunnel-client`. Pour demander un diagnostic détaillé :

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
