*&---------------------------------------------------------------------*
*& Class ZCL_MM_MAT_BDC_RUNNER
*&---------------------------------------------------------------------*
*& The two ways to replay a BDCDATA table, behind one class:
*&
*&  - CALL TRANSACTION: synchronous, one material at a time,
*&    messages come back immediately and each row gets a
*&    verdict from ZCL_MM_BDC_LOG_PARSER. This is the mode a
*&    batch job wants, because the job log can say exactly
*&    which rows failed and why.
*&  - Batch input session (BDC_OPEN_GROUP / BDC_INSERT /
*&    BDC_CLOSE_GROUP): the rows are queued for SM35, where
*&    a user processes them, sees the error screens and can
*&    correct and reprocess. The program learns nothing
*&    about the outcome - queued is not done, and the result
*&    type says so instead of pretending success.
*&
*& Display mode is a parameter, never hardcoded: 'N' (no
*& display) for the batch job, 'E' (errors only) when a human
*& is watching a first run, 'A' (all screens) only to debug
*& a recording. UPDATE 'S' is synchronous so the messages
*& belong to the row that produced them.
*&
*& Honest note, also in the README: for material master data
*& a BAPI exists (BAPI_MATERIAL_SAVEDATA), and in a real
*& project that is the first choice - no screens, no view
*& selection, structured return. This runner demonstrates
*& the batch-input mechanics for the transactions that have
*& no BAPI, and for the legacy sessions still living in SM35
*& in every long-lived system.
*&---------------------------------------------------------------------*
CLASS zcl_mm_mat_bdc_runner DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    CONSTANTS co_tcode          TYPE string VALUE 'MM02'.
    CONSTANTS co_max_group_len  TYPE i VALUE 12.

    TYPES: BEGIN OF ty_row_result,
             material TYPE string,
             status   TYPE c LENGTH 1,
             message  TYPE string,
           END OF ty_row_result.
    TYPES ty_row_results TYPE STANDARD TABLE OF ty_row_result
      WITH EMPTY KEY.

    TYPES: BEGIN OF ty_session_result,
             group_name TYPE string,
             inserted   TYPE i,
             failed     TYPE i,
             message    TYPE string,
           END OF ty_session_result.

    METHODS constructor.

    " Assumes validated input (builder VALIDATE with no
    " error finding). One CALL TRANSACTION per material:
    " a failed row never takes the following rows with it.
    METHODS run_call_transaction
      IMPORTING
        it_inputs         TYPE zcl_mm_mat_bdc_builder=>ty_inputs
        iv_mode           TYPE c DEFAULT 'N'
      RETURNING
        VALUE(rt_results) TYPE ty_row_results.

    METHODS create_session
      IMPORTING
        it_inputs        TYPE zcl_mm_mat_bdc_builder=>ty_inputs
        iv_group_name    TYPE string
        iv_keep          TYPE abap_bool DEFAULT abap_false
      RETURNING
        VALUE(rs_result) TYPE ty_session_result.

  PRIVATE SECTION.
    DATA mo_builder TYPE REF TO zcl_mm_mat_bdc_builder.
    DATA mo_parser  TYPE REF TO zcl_mm_bdc_log_parser.
ENDCLASS.


CLASS zcl_mm_mat_bdc_runner IMPLEMENTATION.

  METHOD constructor.
    mo_builder = NEW #( ).
    mo_parser = NEW #( ).
  ENDMETHOD.

  METHOD run_call_transaction.
    IF iv_mode NA 'AEN'.
      LOOP AT it_inputs INTO DATA(ls_bad).
        APPEND VALUE #( material = condense( ls_bad-material )
                        status   = 'E'
                        message  = |Invalid display mode { iv_mode }|
                      ) TO rt_results.
      ENDLOOP.
      RETURN.
    ENDIF.

    LOOP AT it_inputs INTO DATA(ls_input).
      DATA(lt_bdcdata) = mo_builder->build( ls_input ).
      DATA lt_messages TYPE zcl_mm_bdc_log_parser=>ty_messages.

      CALL TRANSACTION co_tcode
        USING lt_bdcdata
        MODE iv_mode
        UPDATE 'S'
        MESSAGES INTO lt_messages.
      DATA(lv_subrc) = sy-subrc.

      DATA(ls_parsed) = mo_parser->parse( lt_messages ).
      DATA(lv_message) = COND string(
        WHEN ls_parsed-first_error IS NOT INITIAL
          THEN ls_parsed-first_error
        WHEN ls_parsed-last_success IS NOT INITIAL
          THEN ls_parsed-last_success
        ELSE |No message returned, sy-subrc = { lv_subrc }| ).

      APPEND VALUE #( material = condense( ls_input-material )
                      status   = ls_parsed-status
                      message  = lv_message ) TO rt_results.
    ENDLOOP.
  ENDMETHOD.

  METHOD create_session.
    rs_result-group_name = condense( iv_group_name ).

    IF rs_result-group_name IS INITIAL
      OR strlen( rs_result-group_name ) > co_max_group_len.
      rs_result-failed = lines( it_inputs ).
      rs_result-message =
        'Session name must have 1 to 12 characters'.
      RETURN.
    ENDIF.

    DATA lv_group TYPE c LENGTH 12.
    lv_group = rs_result-group_name.
    DATA lv_keep TYPE c LENGTH 1.
    lv_keep = COND #( WHEN iv_keep = abap_true THEN 'X'
                      ELSE ' ' ).

    CALL FUNCTION 'BDC_OPEN_GROUP'
      EXPORTING
        client = sy-mandt
        group  = lv_group
        user   = sy-uname
        keep   = lv_keep
      EXCEPTIONS
        OTHERS = 1.
    IF sy-subrc <> 0.
      rs_result-failed = lines( it_inputs ).
      rs_result-message = 'BDC_OPEN_GROUP failed'.
      RETURN.
    ENDIF.

    LOOP AT it_inputs INTO DATA(ls_input).
      DATA(lt_bdcdata) = mo_builder->build( ls_input ).
      CALL FUNCTION 'BDC_INSERT'
        EXPORTING
          tcode     = co_tcode
        TABLES
          dynprotab = lt_bdcdata
        EXCEPTIONS
          OTHERS    = 1.
      IF sy-subrc = 0.
        rs_result-inserted = rs_result-inserted + 1.
      ELSE.
        rs_result-failed = rs_result-failed + 1.
      ENDIF.
    ENDLOOP.

    CALL FUNCTION 'BDC_CLOSE_GROUP'
      EXCEPTIONS
        OTHERS = 1.
    IF sy-subrc <> 0.
      rs_result-message =
        'BDC_CLOSE_GROUP failed - check SM35 before rerun'.
    ELSE.
      rs_result-message =
        'Session created - process and check errors in SM35'.
    ENDIF.
  ENDMETHOD.

ENDCLASS.
