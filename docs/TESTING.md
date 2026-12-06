# Tests et intégration continue

Version : 1.1.9  
Dernière mise à jour : 2026-12-06 06:41:32 (Europe/Paris)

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

Le workflow [CI](../.github/workflows/ci.yml) s'exécute sur les demandes de fusion et les changements de `main`. Il comporte un job Windows avec un délai maximal de 20 minutes.

| Étape | Contrôle |
|---|---|
| Analyse PowerShell | Analyse syntaxique des cinq scripts ciblés et vérification de leur encodage UTF-8 avec BOM. |
| PSScriptAnalyzer | Version 1.25.0 épinglée ; tout diagnostic de sévérité Error ou Warning bloque le job. |
| Simulation Windows | Saisie masquée et retour arrière, DPAPI, rejet d'un secret corrompu, exécution contrôlée de npm.cmd et propagation de son code de sortie, rejet de npm.ps1, sélection du moteur PowerShell, isolation des erreurs par candidat lors de la découverte, classement explicite du fallback 5.1, classification de l'annulation UAC (code 1223) et des erreurs génériques de lancement, vérification des chemins de confiance, rejet d'un exécutable hors Program Files, application des ACL du runtime, neutralisation des variables Node/npm et des autorités TLS utilisateur, validation du SHA-256 d'une entrée ZIP valide et rejet des archives sans entrée ou avec entrées dupliquées, redirection des profils/états tunnel vers Program Files, vérification des racines système .NET et isolement du dossier temporaire, formatage et expurgation des journaux, acceptation des préversions, compatibilité des anciennes configurations, verrou exclusif, arrêt de l'arbre tunnel-client, empreinte SHA-256 et propagation des codes d'erreur. |
| Syntaxe JavaScript | `npm run check` découvre récursivement tous les fichiers `.js` et `.mjs` sous `src/`, `test/`, `fixtures/` et `scripts/`, puis vérifie leur syntaxe. |
| Tests Node.js | `npm test`, sous Node.js 22 et 24 : négociation MCP stdio, découverte et appel de l'outil, protection de la clé runtime, sorties standard/erreur, validation du répertoire de travail (chemin absent, vide ou fichier refusé), limite de quatre commandes simultanées et libération d'une place après fermeture, codes de sortie, Unicode, limite combinée stdout/stderr de 4 Mio, arrêt après timeout des processus enfants et petits-enfants, échec de terminaison borné, sélection des lignes LTS Node.js, suivi des séries PowerShell stable/LTS, validation des assets tunnel et vérification des SHA-256. |
| Audit des dépendances | `npm audit --audit-level=high`. |
| Revue des dépendances | Dependency Review sur les PR ; les vulnérabilités de sévérité élevée ou critique bloquent le job. |

## Compatibilité des moteurs PowerShell

La CI distingue Windows PowerShell 5.1 du moteur PowerShell 7. Le job historique « Vérifications Windows » conserve l'exécution complète sous Windows PowerShell 5.1. Un job complémentaire exécute les tests d'intégration Windows et MCP sous le PowerShell 7 déjà fourni par le runner GitHub Actions. Le job principal conserve les mêmes tests sous Windows PowerShell 5.1.

Les environnements PowerShell vérifiés par la CI actuelle et les validations historiques sont :

| Moteur | Version | Rôle |
|---|---:|---|
| Windows PowerShell | 5.1 (fourni par Windows) | Référence de compatibilité historique |
| PowerShell 7 | Version préinstallée sur le runner Windows | Vérification courante, version non épinglée |
| PowerShell 7 | 7.0.0, 7.6.6 et 7.7.0 | Versions vérifiées dans les PR précédentes |

La CI valide le moteur fourni par le runner au moment du run ; elle ne constitue pas une liste blanche. Setup accepte toute version PowerShell 7 ou ultérieure signée par Microsoft à partir de 7.0.0, préversion comprise. Une version hors matrice n'est pas garantie par les tests du dépôt.

Le minimum technique PowerShell 7.0.0 est confirmé par le succès des tests d'intégration Windows et MCP dans la [CI de la PR #32](https://github.com/Nabouna32/PowerShell-MCP-Windows/actions/runs/47573651164).

Le paramètre POWERSHELL_MCP_EXECUTABLE sélectionne explicitement le binaire réellement lancé par le serveur Node.js. Le moteur est choisi avant l'élévation et doit provenir de Program Files ou du répertoire Windows protégé, avec signature Microsoft valide et ACL non modifiables par l'utilisateur. Le runtime de production est copié dans Program Files ; la CI vérifie les chemins et l'application des permissions sur un dossier de simulation. Les anciens champs powerShellExecutable sont ignorés.

Les résultats CI des PR #30 et #32 ont confirmé historiquement les tests d'intégration Windows et MCP sous Windows PowerShell 5.1, PowerShell 7.0.0, 7.6.6 LTS et 7.7.0 stable sur runners x64. La CI actuelle vérifie Node.js 22 et 24 sous Windows PowerShell 5.1 et exécute aussi les tests sous le PowerShell 7 fourni par le runner. L'architecture ARM64 n'est pas encore couverte par la CI.

Un succès CI démontre que les parcours couverts fonctionnent sur la version testée ; il ne prouve pas automatiquement la compatibilité avec toutes les versions intermédiaires, futures ou non testées. La matrice est un échantillon de validation et ne constitue pas une liste blanche : les versions hors matrice respectant le minimum technique restent sélectionnables, avec une réserve explicite sur l'absence de validation. La compatibilité technique, le niveau de support Microsoft et la version recommandée par le projet doivent rester trois informations distinctes.

## Analyse CodeQL

Le workflow [CodeQL](../.github/workflows/codeql.yml) analyse le code JavaScript/TypeScript sur les PR, les changements de `main` et selon un calendrier hebdomadaire.

**Limite importante : CodeQL n'analyse pas les scripts PowerShell de ce dépôt.** Leur contrôle repose sur l'analyse syntaxique, PSScriptAnalyzer et les tests exécutés sur Windows.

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
