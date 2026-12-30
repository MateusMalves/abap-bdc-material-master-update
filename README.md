# ABAP Batch Input (BDC) — Material Master Mass Update (MM02)

Alteração em massa de dados básicos do material (descrição e peso bruto) por **batch input**: a sequência de telas da `MM02` montada como tabela `BDCDATA`, validada inteira antes de qualquer tela ser replayada, e executada de dois jeitos — `CALL TRANSACTION` síncrono com veredito por linha, ou sessão de batch input pra processar na `SM35`.

Projeto da trilha SAP ABAP — degrau **batch input / BDC**, depois da base clássica, CDS, upload, BAPI e BAdI. SAP em formação, engenharia sênior: a bagagem de quem já escreveu job batch com staging, dry-run e log auditável em Python aplicada ao vocabulário ABAP, sem se vender como experiente em SAP.

## A pergunta que ele responde

> Como alterar milhares de materiais por uma transação que só tem tela — sem aplicar metade do lote e morrer na linha 400, e sem fingir que "enfileirou na SM35" é o mesmo que "gravou"?

## A decisão antes do código: BAPI primeiro, BDC quando não há BAPI

Pra cadastro de material **existe** BAPI (`BAPI_MATERIAL_SAVEDATA`), e num projeto real ela é a primeira escolha: sem tela, sem seleção de visão, retorno estruturado em `BAPIRET2`, sem depender de default do usuário. BDC é o caminho quando a transação não tem BAPI nem IDoc, quando o processo já vive em sessões `SM35` que o usuário sabe reprocessar, ou em migração legada onde a gravação `SHDB` é o contrato disponível.

Este projeto demonstra a mecânica do BDC num objeto conhecido justamente pra decisão ficar explícita — e o desenho isola o que muda se trocar o executor: validação e staging não sabem se quem grava é tela replayada ou BAPI. Quem só sabe fazer BDC usa BDC em tudo; quem sabe os dois escolhe.

## Como funciona

```
staging ZMM_MAT_STG (status N)
  → validar TODAS as linhas (qualquer erro aborta, nada executa)
  → dry-run (padrão): monta BDCDATA de cada linha, reporta, não grava
  → CALL TRANSACTION MM02 por linha (MODE N/E/A, UPDATE S)
        mensagens BDCMSGCOLL → veredito S/E/U → status D/E no staging
    ou sessão BDC_OPEN_GROUP/BDC_INSERT/BDC_CLOSE_GROUP
        → SM35 processa → status Q (enfileirado ≠ gravado)
```

| Objeto | Papel |
|---|---|
| `ZCL_MM_MAT_BDC_BUILDER` | Validação pura + montagem da `BDCDATA`. O mapeamento de tela (programa, dynpros, campos, OK codes) mora em constantes aqui — regravar com `SHDB` é trocar constante, não caçar campo em relatório |
| `ZCL_MM_BDC_LOG_PARSER` | `BDCMSGCOLL` → veredito. Qualquer `E`/`A` reprova a linha mesmo com `S` junto; silêncio é `U` (desconhecido), nunca sucesso |
| `ZCL_MM_MAT_BDC_RUNNER` | Os dois executores: `CALL TRANSACTION` com log imediato por linha, ou sessão pra `SM35`. Modo de exibição é parâmetro (`N` batch, `E` primeira execução assistida, `A` só pra depurar gravação) |
| `ZMM_MAT_BDC_UPDATE` | Programa batch: lê staging, valida tudo, dry-run por padrão, log em spool (é job, o log é a trilha de auditoria), atualiza status do staging |

## Regras e armadilhas tratadas

- **Validar tudo antes de executar qualquer coisa.** Material vazio/longo demais, descrição > 40, peso negativo, peso sem unidade (ou unidade sem peso), unidade fora da lista, linha sem nenhuma alteração e **material duplicado no lote** (o estado final dependeria da ordem — recusa em vez de deixar a última linha vencer em silêncio).
- **Só campo alterado entra na tela.** Descrição vazia significa "manter a atual", nunca "limpar". Campo fora da `BDCDATA` não é tocado pelo replay.
- **Valor de campo BDC é caractere e passa por conversão de tela.** Peso formatado à mão com ponto decimal (`FORMAT_WEIGHT`), nunca com `WRITE ... TO`, que usaria a notação decimal do usuário da sessão (`SU01`) — a armadilha clássica de gravar `1.250` virando `1250` ou vice-versa. O usuário da sessão precisa estar com ponto decimal; isso está declarado, não escondido.
- **Seleção de visão é o ponto frágil.** `MSICHTAUSW-KZSEL(01)` assume que Dados básicos 1 é a primeira visão selecionável pro usuário da sessão. Default de visão do usuário, visões mantidas do material e release mudam a sequência — por isso o mapeamento está isolado em constantes e a instrução é regravar com `SHDB` no sistema alvo antes de usar.
- **Sessão ≠ sucesso.** No modo sessão o programa só sabe que enfileirou; o status no staging é `Q` e o erro aparece na `SM35`, onde o usuário corrige e reprocessa. Nome de sessão tem no máximo 12 caracteres (`BDC_OPEN_GROUP`), validado antes de abrir.
- **Uma transação por material no modo síncrono.** Linha que falha não derruba as seguintes, e `UPDATE 'S'` garante que as mensagens pertencem à linha que as gerou.

## Staging (documentado, não criado aqui)

Tabela `ZMM_MAT_STG` via `SE11` num sistema real: `MANDT`, `MATNR` (18), `MAKTX` (40), `BRGEW` (quantidade, 3 decimais), `GEWEI` (3), `STATUS` (1: `N` novo, `D` feito, `E` erro, `Q` enfileirado). Quem alimenta o staging (arquivo validado, interface, migração) é outro processo — aqui ele é a fila de entrada com estado, igual staging de ETL.

## Estrutura

```
src/
  zcl_mm_mat_bdc_builder.clas.abap             " validação + BDCDATA
  zcl_mm_mat_bdc_builder.clas.testclasses.abap " 15 testes ABAP Unit
  zcl_mm_bdc_log_parser.clas.abap              " BDCMSGCOLL -> veredito
  zcl_mm_bdc_log_parser.clas.testclasses.abap  " 6 testes ABAP Unit
  zcl_mm_mat_bdc_runner.clas.abap              " CALL TRANSACTION + sessão SM35
  zmm_mat_bdc_update.prog.abap                 " programa batch, dry-run padrão
EXPLICACAO.md                                  " conceito a conceito, SQL/Python
CHANGELOG.md
abaplint.json                                  " lint estático
.github/workflows/abaplint.yml                 " CI: abaplint a cada push/PR
```

Nomes de arquivo no padrão abapGit, prontos para importar num sistema de prática.

## Validação — e o limite dela, dito plainamente

- Lint estático com [abaplint](https://abaplint.org): **0 issues** (local e na CI), sintaxe ABAP 7.54.
- **Nada foi executado num sistema SAP** (produtivo nem de prática): não há sistema ligado neste ambiente. CI verde significa ABAP bem-formado e parseável, **não** `MM02` gravando material. Os 21 testes ABAP Unit também não rodaram.
- O mapeamento de tela (`SAPLMGMM` 0060 → 0070 → 4004, campos `RMMG1-MATNR`, `MSICHTAUSW-KZSEL(01)`, `MAKT-MAKTX`, `MARA-BRGEW`/`GEWEI`, OK codes `=ENTR`/`=BU`) segue a gravação clássica da `MM02` — **confirmar/regravar com `SHDB` no release alvo**, com o usuário da sessão, antes de qualquer uso.
- Com um sistema de prática: importar via abapGit, criar `ZMM_MAT_STG` (SE11), gravar a sequência no `SHDB` e conferir as constantes, rodar dry-run, depois modo `E` com um material, e só então lote em modo `N`.

## Limitações conhecidas

- **Descrição no idioma de logon.** `MAKT-MAKTX` na tela de dados básicos é a descrição do idioma da sessão; lote multilíngue exigiria uma sessão por idioma ou a BAPI — outro motivo pra BAPI ser a primeira escolha neste objeto.
- **Sem leitura prévia do material.** Não confere se o material existe nem se o valor já é o desejado (idempotência é parcial: reaplicar o mesmo valor grava de novo, sem dano, mas gera documento de alteração). Conferir existência seria um `SELECT` em `MARA` antes — fora do escopo declarado deste degrau.
- **Peso bruto só, sem peso líquido/volume.** Escopo de um degrau, não esquecimento.
- **Status do staging no modo sessão não volta.** Depois que o usuário processa na `SM35`, nada atualiza `Q` pra `D`/`E` — fechar esse ciclo exigiria ler o log da sessão (`APQI`/`APQD`) ou processar sempre síncrono.

> Honestidade de escopo: projeto de estudo da trilha SAP ABAP, de quem está estudando SAP ABAP/CDS/RAP (em formação, ainda sem trabalho em SAP) com experiência prévia longa em backend Python, banco de dados e DevOps/Cloud. Não executado em sistema SAP produtivo nem de prática.
