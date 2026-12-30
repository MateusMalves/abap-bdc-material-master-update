# Changelog

## 0.1.0 — 2026-12-30

- Degrau 9 da escada de cobertura SAP ABAP: batch input / BDC.
- `ZCL_MM_MAT_BDC_BUILDER`: validação de lote inteiro (duplicidade, peso/unidade, limites de campo) e montagem da `BDCDATA` da `MM02` com mapeamento de tela isolado em constantes; peso formatado com ponto decimal à mão.
- `ZCL_MM_BDC_LOG_PARSER`: `BDCMSGCOLL` → veredito conservador (erro vence sucesso, silêncio é desconhecido).
- `ZCL_MM_MAT_BDC_RUNNER`: `CALL TRANSACTION` síncrono com veredito por linha e sessão de batch input para `SM35`.
- `ZMM_MAT_BDC_UPDATE`: programa batch sobre staging `ZMM_MAT_STG`, dry-run por padrão, status `N`/`D`/`E`/`Q`.
- 21 testes ABAP Unit escritos (não executados — sem sistema SAP); abaplint 0 issues.
- Decisão documentada: para material existe `BAPI_MATERIAL_SAVEDATA` e ela é a primeira escolha em projeto real; BDC demonstrado para transações sem BAPI e sessões legadas.
