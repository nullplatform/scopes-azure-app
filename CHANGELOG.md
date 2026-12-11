# Changelog

## [1.0.1](https://github.com/nullplatform/scopes-azure-app/compare/v1.0.0...v1.0.1) (2026-12-11)


### Bug Fixes

* **deps:** bump nullplatform/scopes/worker-bridge from 2.0.7 to 2.0.9 ([#4](https://github.com/nullplatform/scopes-azure-app/issues/4)) ([e4aa5eb](https://github.com/nullplatform/scopes-azure-app/commit/e4aa5eb37ae073bdb53c5d29ddf983e344563ca3))

## [1.0.0](https://github.com/nullplatform/scopes-azure-app/compare/0.0.1...v1.0.0) (2026-12-10)


### ⚠ BREAKING CHANGES

* scopes created with 0.0.1 are not adopted. The state key is now one per scope, the App Service is created by create-scope, the 1 GB size is removed and the custom_domains capability is dropped from the service specification.

### Features

* rebuild the Azure App Service scope as a worker-bridge package ([#3](https://github.com/nullplatform/scopes-azure-app/issues/3)) ([0a3f069](https://github.com/nullplatform/scopes-azure-app/commit/0a3f06930bc7795639dbca9244474cc14087ace1))

## Changelog
