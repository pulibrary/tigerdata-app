# 18. CSS in the DAMS

Date: 2026-12-07

## Status

Discussion

## Context

The look and feel of the DAMS is customized in a stylesheet that is part of a [TigerData Java plugin](https://github.com/PrincetonUniversity/td-mf-java-plugin) in the TigerData pipeline.  The base CSS file ships with Mediaflux.  A reference copy is kept [here](https://github.com/PrincetonUniversity/td-mf-java-plugin/blob/main/resources/css/application.css) but is not the version that is deployed.  The override CSS file provides us with the only way to make changes to the CSS.  It lives [here](https://github.com/PrincetonUniversity/td-mf-java-plugin/blob/main/resources/css/application-dams.css).  The CSS customizations are delivered through the TigerData Java plugin.  The management of the stylesheet should be clearly documented in an ADR, so that it is unambiguous how and by whom changes can be made to the look and feel of the DAMS.

In any environment, these files can be obtained from Mediaflux via the following commands:

```
asset.content.get :id path=/mflux/plugins/dams/gui/www/resources/css/application.css :out !auto
asset.content.get :id path=/mflux/plugins/dams/gui/www/resources/css/application-dams.css :out !auto
```

## Decision

The stylesheet will continue to live in the TigerData Java plugin repository.  Developers in Research Computing or RDSS are welcome to make changes in the form of PRs to that repository as needed.  Developers can make local changes as part of development within their Mediaflux Docker containers.  Changes will only be visible for review when the version of the plugin containing those changes is delivered through the automation pipeline.

## Consequences

In order for changes to the DAMS look and feel to be available for acceptance testing, the changes need to be shipped all the way through the automation pipeline.