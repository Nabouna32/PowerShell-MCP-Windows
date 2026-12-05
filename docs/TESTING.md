# Tests et intégration continue

Version : 1.0.9  
Dernière mise à jour : 2026-12-05 23:01:13 (Europe/Paris)

Ce document décrit ce que les contrôles automatisés vérifient réellement et ce qu'ils ne prouvent pas.

## Vérifications locales pour les contributeurs

Environnement attendu : Windows 10/11, Node.js 22 ou supérieur et Windows PowerShell 5.1 ou PowerShell 7 à partir du minimum technique validé 7.0.0. La CI teste PowerShell 7.0.0, 7.6.6 LTS et 7.7.0 stable. Les autres versions 7 signées par Microsoft et supérieures au minimum restent acceptées avec avertissement si elles ne sont pas couvertes par la matrice. Un test unitaire vérifie que la version stable la plus récente est préférée à une LTS plus ancienne et à une préversion de même version.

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
| Analyse PowerShell | Analyse syntaxique des quatre scripts ciblés et vérification de leur encodage UTF-8 avec BOM. |
| PSScriptAnalyzer | Version 1.25.0 épinglée ; tout diagnostic de sévérité Error ou Warning bloque le job. |
| Simulation Windows | Saisie masquée et retour arrière, DPAPI, rejet d'un secret corrompu, configuration et choix du moteur MCP, priorité à la version compatible la plus récente, compatibilité des anciennes configurations, rejet d'un exécutable absent ou non signé, verrou exclusif et libération, arrêt de l'arbre tunnel-client, empreinte SHA-256, archive ZIP, arguments du client de tunnel et propagation de ses codes d'erreur. |
| Syntaxe JavaScript | `npm run check` découvre récursivement tous les fichiers `.js` et `.mjs` sous `src/`, `test/`, `fixtures/` et `scripts/`, puis vérifie leur syntaxe. |
| Tests Node.js | `npm test`, sous Node.js 22 et 24 : négociation MCP stdio, découverte et appel de l'outil, protection de la clé runtime, sorties standard/erreur, répertoire de travail, codes de sortie, Unicode, limite combinée stdout/stderr de 4 Mio, arrêt après timeout des processus enfants et petits-enfants, et échec de terminaison borné. |
| Audit des dépendances | `npm audit --audit-level=high`. |
| Revue des dépendances | Dependency Review sur les PR ; les vulnérabilités de sévérité élevée ou critique bloquent le job. |

## Compatibilité des moteurs PowerShell

La CI distingue Windows PowerShell 5.1 du moteur PowerShell 7. Le job historique « Vérifications Windows » conserve l'exécution complète sous Windows PowerShell 5.1. Un job complémentaire appelle directement la fonction `Install-PowerShellRuntime` de Setup en mode chargement de fonctions, télécharge les archives officielles PowerShell 7, vérifie leur SHA-256 épinglée, extrait le runtime et vérifie sa version. Il exécute ensuite les tests d'intégration et les tests Node.js/MCP avec le moteur explicitement sélectionné par `POWERSHELL_MCP_EXECUTABLE`.

La matrice actuellement épinglée vérifie :

| Moteur | Version | Rôle |
|---|---:|---|
| Windows PowerShell | 5.1 (fourni par Windows) | Référence de compatibilité historique |
| PowerShell | 7.0.0 | Plancher technique validé ; version hors support Microsoft |
| PowerShell | 7.6.6 LTS | Branche LTS recommandée |
| PowerShell | 7.7.0 stable | Version stable recommandée |

Les versions 7 de la matrice sont téléchargées depuis les releases officielles du dépôt PowerShell et leur empreinte SHA-256 est vérifiée avant extraction. La version 7.0.0 sert à valider le plancher technique, mais elle n'est plus maintenue par Microsoft et n'est pas recommandée pour un usage réel. Les versions de la matrice décrivent uniquement les versions testées : elles ne limitent pas la sélection des versions existantes. Setup accepte toute version PowerShell 7 signée par Microsoft à partir de 7.0.0, y compris une préversion plus récente, après avertissement si elle est hors matrice.

Le minimum technique PowerShell 7.0.0 est confirmé par le succès des tests d'intégration Windows et MCP dans la [CI de la PR #32](https://github.com/Nabouna32/PowerShell-MCP-Windows/actions/runs/47573651164).

Le paramètre `POWERSHELL_MCP_EXECUTABLE` sélectionne explicitement le binaire réellement lancé par le serveur Node.js. En production, Start le définit à partir du chemin absolu enregistré dans `config.json`. Une ancienne configuration sans ce champ sélectionne explicitement Windows PowerShell 5.1 ; un chemin configuré mais absent provoque une erreur et ne déclenche aucun changement de moteur. Les scripts Setup et Start restent amorcés par Windows PowerShell 5.1.

Les résultats CI de la PR #30 ont confirmé le succès des tests d'intégration Windows et MCP sous Windows PowerShell 5.1, PowerShell 7.6.6 LTS et PowerShell 7.7.0 stable sur runners x64. La CI de la PR #32 a confirmé le succès des tests d'intégration Windows et MCP sous PowerShell 7.0.0, 7.6.6 LTS et 7.7.0 stable sur runners x64. Node.js 22 et 24 sont vérifiés sous Windows PowerShell 5.1 ; les deux moteurs PowerShell 7 sont vérifiés sous Node.js 22. L'architecture ARM64 dispose des archives officielles et du chemin d'installation correspondant, mais n'est pas encore exécutée par la matrice CI.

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
