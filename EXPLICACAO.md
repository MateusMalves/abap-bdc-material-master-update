# Explicação — batch input / BDC, ancorado em SQL e Python

Roteiro pra replicar sozinho. A ideia central: **BDC é automação de tela oficial**. Não existe API; existe uma gravação dos campos que um humano preencheria, replayada pelo kernel. Tudo no projeto nasce de respeitar isso — e de saber quando não usar.

## O mapa mental (Python/SQL → ABAP)

| Você já conhece | No BDC |
|---|---|
| Script de UI automation (Playwright/Selenium) dirigindo um formulário sem API | `BDCDATA`: lista ordenada de "tela X, campo Y = valor, botão Z" |
| Gravar macro / codegen do Playwright | `SHDB`: você executa a transação uma vez, ele gera a sequência de telas e campos |
| Fila de jobs com tela de reprocessamento (DLQ) | Sessão de batch input processada na `SM35`: erro para na tela, usuário corrige e reprocessa |
| Rodar síncrono e capturar stdout/stderr por item | `CALL TRANSACTION ... MESSAGES INTO` devolve `BDCMSGCOLL` por chamada |
| Headed / headless / só mostrar erro | `MODE 'A'` (todas as telas) / `'N'` (nenhuma) / `'E'` (só telas com erro) |
| Tabela staging de ETL com coluna de status | `ZMM_MAT_STG` com `N`/`D`/`E`/`Q` |
| `--dry-run` em script de migração | `P_DRY` marcado por padrão: monta tudo, grava nada |
| API REST de verdade em vez de scraping | BAPI em vez de BDC — a decisão do README |

## Passo a passo da replicação

### 1. Entenda a BDCDATA antes de escrever classe

Uma `BDCDATA` é uma tabela onde cada linha é uma de duas coisas:

- **Linha de tela**: `PROGRAM`, `DYNPRO`, `DYNBEGIN = 'X'` — "agora estamos nesta tela".
- **Linha de campo**: `FNAM`, `FVAL` — "neste campo, digite isto". Botão também é campo: `FNAM = 'BDC_OKCODE'`, `FVAL = '=BU'` (salvar).

Em Python seria uma lista de tuplas `[("screen", "SAPLMGMM", "0060"), ("field", "RMMG1-MATNR", "MAT-1000"), ("okcode", "=ENTR"), ...]`. O builder monta exatamente isso; os métodos `APPEND_SCREEN`/`APPEND_FIELD` são só pra não repetir a estrutura.

Sequência da `MM02` neste projeto: tela inicial `0060` (qual material) → seleção de visão `0070` (marca Dados básicos 1) → dados básicos `4004` (campos + salvar). Dados básicos são nível cliente, por isso não há tela de níveis organizacionais (centro/depósito) no meio — escolher um campo de nível cliente foi decisão pra manter a sequência curta e honesta.

### 2. Validação é função pura, antes de tudo

`VALIDATE` recebe a lista inteira e devolve achados (`E` bloqueia). Repare no que ela pega que a tela pegaria tarde demais: duplicidade no lote, peso sem unidade, linha sem alteração. É o mesmo desenho dos degraus anteriores: regra testável sem sistema, executor fino na borda.

Equivalência: é o `validate(rows) -> list[Error]` do seu ingest em Python, rodando sobre o staging inteiro antes do primeiro `INSERT` — aqui, antes da primeira tela.

### 3. O executor síncrono: CALL TRANSACTION

```abap
CALL TRANSACTION 'MM02'
  USING lt_bdcdata
  MODE iv_mode        " 'N' batch, 'E' assistido, 'A' debug
  UPDATE 'S'          " síncrono: mensagem pertence a esta linha
  MESSAGES INTO lt_messages.
```

Não há retorno estruturado. `lt_messages` (`BDCMSGCOLL`) é tudo que as telas disseram. Por isso existe o parser: transformar "pilha de mensagens" em veredito é regra, e regra sem teste vira superstição. A regra conservadora — erro vence sucesso, silêncio é desconhecido — é a mesma de quem já viu job "verde" que não gravou nada.

### 4. O executor enfileirado: sessão SM35

`BDC_OPEN_GROUP` (nome ≤ 12 caracteres) → `BDC_INSERT` por material → `BDC_CLOSE_GROUP`. Depois disso o programa acabou e **nada foi gravado ainda**: um usuário abre a `SM35`, processa, e os erros param na tela pra correção manual.

Quando cada um: job noturno que precisa de log por linha → `CALL TRANSACTION`. Processo onde o usuário de negócio é dono da correção → sessão. Confundir os dois ("criei a sessão, então migrou") é o erro que o status `Q` no staging existe pra impedir.

### 5. As duas armadilhas que o código trata de propósito

**Decimal.** Campo BDC é texto que passa por conversão de tela. `1.250` com usuário em notação de vírgula pode virar outra coisa. `FORMAT_WEIGHT` formata à mão com ponto — se usasse `WRITE ... TO`, herdaria a notação do usuário da sessão, que é justamente a variável que você não controla. Em Python: é a diferença entre `f"{x:.3f}"` (sempre ponto) e formatar com locale da máquina.

**Seleção de visão.** `MSICHTAUSW-KZSEL(01)` é posição numa lista, não nome. Se o usuário da sessão tem default de visões diferente, a posição 01 pode ser outra visão. Não tem como resolver isso sem sistema — tem como **isolar**: o mapeamento mora em constantes do builder, e regravar com `SHDB` no sistema alvo é trocar constante. Fragilidade declarada e localizada vale mais que fragilidade espalhada.

### 6. Por que não BAPI aqui — e por que seria num projeto real

`BAPI_MATERIAL_SAVEDATA` existe pra este objeto. Num cliente, a conversa é: BAPI primeiro (sem tela, retorno estruturado, idioma explícito na descrição), BDC só onde não há BAPI/IDoc ou onde o processo já vive em `SM35`. Este degrau existe porque sistema antigo sempre tem transação sem API e sessão legada — e porque saber fazer BDC **e** saber quando recusar é o que separa quem estudou de quem só copiou gravação.

Repare que trocar o executor não toca validação nem staging: é a mesma separação serviço/adaptador dos degraus de BAPI e BAdI, agora com três adaptadores possíveis pro mesmo núcleo.

## O que conferir num sistema de prática (quando tiver um)

1. Gravar a `MM02` no `SHDB` com o usuário que rodaria o job e comparar tela a tela com as constantes do builder.
2. Rodar o programa em dry-run com staging de 2–3 materiais.
3. Rodar modo `E` com um material e ver a tela parar só se der erro.
4. Criar sessão e processar na `SM35`, incluindo forçar um erro (material inexistente) pra ver o reprocessamento.
5. Rodar os 21 testes ABAP Unit.

## Resumo de uma frase

BDC é replay de tela com contrato frágil: valide tudo antes, isole o mapeamento, trate mensagem como log não estruturado, nunca confunda enfileirado com gravado — e use BAPI quando ela existir.
