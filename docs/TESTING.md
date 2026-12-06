# Tests et intégration continue

Version : 1.2.11  
Dernière mise à jour : 2026-12-06 10:02:00 (Europe/Paris)

Ce document décrit ce que les contrôles automatisés vérifient réellement et ce qu'ils ne prouvent pas.

## Vérifications locales pour les contributeurs

Environnement attendu : Windows 10/11, Node.js 22 ou supérieur et Windows PowerShell 5.1 ou PowerShell 7 à partir du minimum technique 7.0.0. La CI vérifie aussi le PowerShell 7 préinstallé sur le runner Windows. Toute version PowerShell 7 ou ultérieure signée par Microsoft et au moins égale à 7.0.0 est acceptée, préversion comprise. Les tests vérifient que la version la plus récente est retenue même s'il s'agit d'une préversion, et qu'une stable est préférée à une préversion de même numéro.

Depuis la racine du dépôt :

```powershell
npm ci
npm run check
npm test
npm audit --audit-level=high
```

Pour les scripts PowerShell, installez et exécutez la version de l'analyseur utilisée par la CI :

```powershell
Install-Module PSScriptAnalyzer -RequiredVersion 1.25.0 -Scope CurrentUser -Force
$PowerShellFiles = @(
  "scripts/Setup-PowerShell-MCP.ps1",
  "scripts/Start-PowerShell-MCP.ps1",
  "scripts/PowerShell-MCP-Windows.psm1",
  "scripts/PowerShell-MCP-Presentation.psm1",
  "test/windows-integration.ps1"
)
$Diagnostics = foreach ($Path in $PowerShellFiles) {
  Invoke-ScriptAnalyzer -Path $Path -Severity Error,Warning
}
if ($Diagnostics.Count -gt 0) {
  $Diagnostics | Format-Table RuleName, Severity, ScriptName, Line, Message -Wrap
  throw "PSScriptAnalyzer a détecté des diagnostics Error ou Warning."
}
```

Les tests Windows doivent être exécutés sur Windows ; ils ne constituent pas une suite multiplateforme.

## Workflow CI Windows

Le workflow [CI](../.github/workflows/ci.yml) s'exécute sur les demandes de fusion et les changements de `main`. Ses jobs Windows s'exécutent en parallèle, chacun avec un délai maximal de 20 minutes.

| Étape | Contrôle |
|---|---|
| Analyse PowerShell | Analyse syntaxique des cinq scripts ciblés et vérification de leur encodage UTF-8 avec BOM dans le job de vérification Windows. |
| PSScriptAnalyzer | Version 1.25.0 épinglée ; tout diagnostic de sévérité Error ou Warning bloque le job. |
| Simulation Windows | Saisie masquée et retour arrière, DPAPI, rejet d'un secret corrompu, exécution contrôlée de npm.cmd et propagation de son code de sortie, rejet de npm.ps1, sélection du moteur PowerShell, isolation des erreurs par candidat lors de la découverte, classement explicite du fallback 5.1, classification de l'annulation UAC (code 1223) et des erreurs génériques de lancement, vérification des chemins de confiance, vérification de l'attribut d'organisation `O=Microsoft Corporation` et rejet des organisations ressemblantes, rejet d'un exécutable hors Program Files, application des ACL du runtime, neutralisation des variables Node/npm et des autorités TLS utilisateur, validation du SHA-256 d'une entrée ZIP valide et rejet des archives sans entrée ou avec entrées dupliquées, redirection des profils/états tunnel vers Program Files, exécution des initialiseurs Node et tunnel avec un dossier portable modifiable, vérification des racines système .NET et isolement du dossier temporaire, formatage et expurgation des journaux, acceptation des préversions, compatibilité des anciennes configurations, verrou exclusif, arrêt de l'arbre tunnel-client, empreinte SHA-256 et propagation des codes d'erreur. |
| Syntaxe et tests Node.js | Trois jobs Windows parallèles pour Node.js 22, 24 et 26 exécutent `npm run check` et `npm test`. Les tests couvrent la négociation MCP stdio, la découverte et l'appel de l'outil, la protection de la clé runtime, les sorties standard/erreur, la lecture UTF-8 du script complet sur stdin, les scripts multilignes, les lignes vides, les here-strings, les fonctions, les erreurs non terminantes, les sorties stderr volumineuses, la validation du répertoire de travail, la limite de quatre commandes simultanées, les codes de sortie, l'Unicode, la limite combinée stdout/stderr de 4 Mio, les timeouts et l'arrêt des processus descendants, la sélection des lignes LTS Node.js, le suivi des séries PowerShell stable/LTS et la validation des assets tunnel/SHA-256. |
| Audit des dépendances | `npm audit --audit-level=high`. |
| Revue des dépendances | Dependency Review sur les PR ; les vulnérabilités de sévérité élevée ou critique bloquent le job. |

## Compatibilité des moteurs PowerShell

La CI distingue Windows PowerShell 5.1 du moteur PowerShell 7. Le job de vérification Windows conserve les contrôles historiques sous Windows PowerShell 5.1. Un job complémentaire exécute les tests d'intégration Windows et MCP sous PowerShell 7.6.10 LTS fourni par le runner ; la version exacte et le SHA-256 de son lanceur sont vérifiés avant les tests.

Les environnements PowerShell vérifiés par la CI actuelle et les validations historiques sont :

| Moteur | Version | Rôle |
|---|---:|---|
| Windows PowerShell | 5.1 (fourni par Windows) | Référence de compatibilité historique |
| PowerShell 7 | 7.6.10 LTS | Version exacte attendue sur le runner ; SHA-256 de `pwsh.exe` épinglé et vérifié avant les tests d'intégration et MCP |
| PowerShell 7 | 7.0.0, 7.6.6 LTS et 7.7.0 | Versions vérifiées dans les PR précédentes |

La CI exige PowerShell 7.6.10 exactement et compare le SHA-256 de `pwsh.exe` à la valeur épinglée dans le workflow. Cette empreinte ne couvre que le lanceur, pas l'ensemble des DLL et modules de l'installation ; la confiance dans le reste de l'arborescence repose sur l'image Windows hébergée par GitHub. Si cette image change la version ou le binaire, la CI échoue volontairement jusqu'à revue et mise à jour explicite de la version et de l'empreinte. Setup accepte toute version PowerShell 7 ou ultérieure signée par Microsoft à partir de 7.0.0, préversion comprise. Une version hors matrice n'est pas garantie par les tests du dépôt.

Le minimum technique PowerShell 7.0.0 est confirmé par le succès des tests d'intégration Windows et MCP dans la [CI de la PR #32](https://github.com/Nabouna32/PowerShell-MCP-Windows/actions/runs/47573651164).

Le job PowerShell 7.6.10 réutilise le moteur déjà installé dans `Program Files\PowerShell\7` par l'image du runner. Il ne télécharge ni n'installe de binaire supplémentaire ; il vérifie la version et l'empreinte de `pwsh.exe`, puis exécute les tests avec ce moteur.

Le paramètre POWERSHELL_MCP_EXECUTABLE sélectionne explicitement le binaire réellement lancé par le serveur Node.js. Le moteur est choisi avant l'élévation et doit provenir de Program Files ou du répertoire Windows protégé, avec signature Authenticode valide, attribut d'organisation du certificat exactement égal à `O=Microsoft Corporation` et ACL non modifiables par l'utilisateur. Le runtime de production est copié dans Program Files ; la CI vérifie les chemins et l'application des permissions sur un dossier de simulation. Les anciens champs powerShellExecutable sont ignorés.

Les résultats CI des PR #30 et #32 ont confirmé historiquement les tests d'intégration Windows et MCP sous Windows PowerShell 5.1, PowerShell 7.0.0, 7.6.6 LTS et 7.7.0 stable sur runners x64. La CI actuelle exécute les tests Node.js en parallèle sous Node.js 22, 24 et 26 ; les tests MCP sont aussi exercés sous Windows PowerShell 5.1 et sous PowerShell 7.6.10 LTS épinglé. L'architecture ARM64 n'est pas encore couverte par la CI.

Un succès CI démontre que les parcours couverts fonctionnent sur la version testée ; il ne prouve pas automatiquement la compatibilité avec toutes les versions intermédiaires, futures ou non testées. La matrice est un échantillon de validation et ne constitue pas une liste blanche : les versions hors matrice respectant le minimum technique restent sélectionnables, avec une réserve explicite sur l'absence de validation. La compatibilité technique, le niveau de support Microsoft et la version recommandée par le projet doivent rester trois informations distinctes.

## Évaluation des outils de qualité complémentaires

- **actionlint** vérifie la structure YAML des workflows GitHub Actions, leurs expressions et plusieurs erreurs de configuration. Il est pertinent pour réduire les erreurs de maintenance des fichiers CI.
- **zizmor** recherche des configurations GitHub Actions à risque, notamment autour des permissions, des références d'actions et des contextes d'exécution. Il complète CodeQL, qui analyse ici le code JavaScript/TypeScript et non la configuration des workflows.
- Ces deux outils ne sont pas ajoutés dans cette étape : leur adoption introduirait un nouvel exécutable ou une nouvelle action dans la chaîne CI. Il faut d'abord épingler une version et son intégrité, définir les règles bloquantes et examiner les éventuels faux positifs. Le dépôt conserve en attendant l'épinglage SHA complet des actions, les permissions minimales et `persist-credentials: false` pour checkout.
- **Pester** apporte une structure `Describe/Context/It` et des rapports adaptés aux suites PowerShell. Le harness actuel `test/windows-integration.ps1` est autonome, fonctionne sous Windows PowerShell 5.1 et PowerShell 7 et ne nécessite pas d'installer un framework tiers. Sa migration vers Pester imposerait de convertir les simulations existantes et d'ajouter la gestion d'une dépendance PowerShell. Le gain ne justifie pas cette migration dans cette PR ; le harness actuel est conservé et son évolution reste possible si sa taille ou sa complexité rendent les assertions manuelles difficiles à maintenir.

## Analyse CodeQL

Le workflow [CodeQL](../.github/workflows/codeql.yml) analyse le code JavaScript/TypeScript sur les PR, les changements de `main` et selon un calendrier hebdomadaire.

**Limite importante : CodeQL n'analyse pas les scripts PowerShell de ce dépôt.** Leur contrôle repose sur l'analyse syntaxique, PSScriptAnalyzer et les tests exécutés sur Windows.

## Publication des Releases

Le workflow [release.yml](../.github/workflows/release.yml) est déclenché par un tag de version. Avant publication, il compare le tag à `package.json`, construit l'archive depuis les fichiers suivis par Git, vérifie la présence des lanceurs et composants requis, rejette les dossiers de test/données locales, puis calcule SHA-256. La création effective d'une Release n'est validée que par un run réussi déclenché sur un tag ; les tests CI ordinaires sur une PR ne publient aucune Release.

## Mise à jour des Releases

La CI analyse syntaxiquement le script `scripts/Update-PowerShell-MCP.ps1` et l'inclut dans PSScriptAnalyzer. Les tests Windows chargent ses fonctions sans déclencher d'accès réseau, construisent une archive Release de fixture et vérifient l'extraction d'un paquet valide ainsi que le rejet d'un chemin relatif sortant. Les contrôles statiques vérifient également que Start appelle le helper, que le Setup protégé le copie et que la mise à jour initiale réutilise la configuration et le secret DPAPI existants.

La CI ne publie pas de Release et ne simule pas un remplacement complet dans Program Files avec UAC réel. Elle ne prouve pas non plus le comportement d'un téléchargement GitHub en production, la disponibilité réseau du PC ni la conservation réelle du profil tunnel sur la machine cible. La première mise à jour sur un PC reste à valider manuellement.

## Ce que la CI ne valide pas

La CI utilise des identifiants et des clés fictifs. Elle ne peut pas prouver :

- qu'une vraie clé runtime est autorisée auprès d'OpenAI ;
- que le tunnel réel est associé au bon espace de travail ;
- que le tunnel démarre sur le PC du propriétaire avec son compte Windows ;
- que l'outil apparaît et fonctionne dans une session ChatGPT réelle ;
- que la configuration UAC et DPAPI est correcte sur chaque poste Windows.

Ces vérifications nécessitent une installation réelle. Elles ne doivent pas être présentées comme réussies sur la seule base des simulations CI.

## Interpréter un résultat

Une PR doit être validée sur son SHA exact. Après fusion, les workflows sur le commit de `main` doivent également se terminer avec succès. Un ancien run vert ne valide pas un nouveau commit.


Le module `scripts/component-version-monitor.mjs` est couvert par des tests Node dédiés : sélection des lignes LTS actives depuis le calendrier officiel, choix du dernier correctif Node.js, suivi des séries PowerShell, détection des nouvelles séries non classées, validation des assets tunnel par architecture, calcul des empreintes des nouvelles archives et propagation des erreurs de téléchargement ou de digest.
