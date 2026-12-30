*&---------------------------------------------------------------------*
*& Report ZMM_MAT_BDC_UPDATE
*&---------------------------------------------------------------------*
*& Mass change of material basic data (description, gross
*& weight) by batch input, from a staging table.
*&
*& Flow, in this order, always:
*&   1. Read staging rows with status 'N' (new).
*&   2. Validate ALL rows. Any error finding aborts before
*&      a single screen is replayed - no half-applied batch.
*&   3. Dry-run (default): build every BDCDATA table and
*&      report it, change nothing. A batch program that
*&      writes on its first run, unasked, is a liability.
*&   4. Real run, either CALL TRANSACTION per row (verdict
*&      per row, staging status 'D' done / 'E' error) or a
*&      batch input session for SM35 (status 'Q' queued -
*&      queued is not done; a user processes it there).
*&
*& Staging table ZMM_MAT_STG is documented in the README
*& (SE11 fields); it does not exist in this environment.
*& Output is a plain spool log on purpose: this runs as a
*& batch job, and the log is the audit trail.
*&---------------------------------------------------------------------*
REPORT zmm_mat_bdc_update.

TYPES: BEGIN OF ty_staging,
         matnr TYPE c LENGTH 18,
         maktx TYPE c LENGTH 40,
         brgew TYPE p LENGTH 8 DECIMALS 3,
         gewei TYPE c LENGTH 3,
       END OF ty_staging.

PARAMETERS p_dry  AS CHECKBOX DEFAULT 'X'.
PARAMETERS p_call RADIOBUTTON GROUP run DEFAULT 'X'.
PARAMETERS p_sess RADIOBUTTON GROUP run.
PARAMETERS p_mode TYPE c LENGTH 1 DEFAULT 'N'.
PARAMETERS p_keep AS CHECKBOX.

AT SELECTION-SCREEN.
  IF p_mode NA 'AEN'.
    MESSAGE 'Display mode must be A, E or N' TYPE 'E'.
  ENDIF.

START-OF-SELECTION.
  DATA lt_staging TYPE STANDARD TABLE OF ty_staging
    WITH EMPTY KEY.
  SELECT matnr, maktx, brgew, gewei
    FROM zmm_mat_stg
    WHERE status = 'N'
    INTO CORRESPONDING FIELDS OF TABLE @lt_staging.

  WRITE: / 'Staging rows with status N:', lines( lt_staging ).
  IF lt_staging IS INITIAL.
    WRITE: / 'Nothing to do.'.
    RETURN.
  ENDIF.

  DATA(lo_builder) = NEW zcl_mm_mat_bdc_builder( ).
  DATA lt_inputs TYPE zcl_mm_mat_bdc_builder=>ty_inputs.
  LOOP AT lt_staging INTO DATA(ls_staging).
    APPEND VALUE #( material     = ls_staging-matnr
                    description  = ls_staging-maktx
                    gross_weight = ls_staging-brgew
                    weight_unit  = ls_staging-gewei )
      TO lt_inputs.
  ENDLOOP.

  DATA(lt_findings) = lo_builder->validate( lt_inputs ).
  LOOP AT lt_findings INTO DATA(ls_finding).
    WRITE: / ls_finding-severity, ls_finding-rule_id,
             ls_finding-material, ls_finding-message.
  ENDLOOP.
  IF lo_builder->has_error( lt_findings ) = abap_true.
    WRITE: / 'Validation failed - nothing was executed.'.
    RETURN.
  ENDIF.

  IF p_dry = abap_true.
    LOOP AT lt_inputs INTO DATA(ls_input).
      DATA(lt_bdcdata) = lo_builder->build( ls_input ).
      WRITE: / 'DRY-RUN', condense( ls_input-material ),
               'BDCDATA lines:', lines( lt_bdcdata ).
    ENDLOOP.
    WRITE: / 'Dry-run only - uncheck P_DRY to execute.'.
    RETURN.
  ENDIF.

  DATA(lo_runner) = NEW zcl_mm_mat_bdc_runner( ).

  IF p_call = abap_true.
    DATA(lt_results) = lo_runner->run_call_transaction(
      it_inputs = lt_inputs
      iv_mode   = p_mode ).
    LOOP AT lt_results INTO DATA(ls_result).
      WRITE: / ls_result-status, ls_result-material,
               ls_result-message.
      DATA lv_status TYPE c LENGTH 1.
      lv_status = COND #( WHEN ls_result-status = 'S'
                          THEN 'D' ELSE 'E' ).
      UPDATE zmm_mat_stg
        SET status = @lv_status
        WHERE matnr = @ls_result-material.
    ENDLOOP.
  ELSE.
    DATA(ls_session) = lo_runner->create_session(
      it_inputs     = lt_inputs
      iv_group_name = 'ZMM_MAT_UPD'
      iv_keep       = xsdbool( p_keep = 'X' ) ).
    WRITE: / 'Session', ls_session-group_name,
             'inserted:', ls_session-inserted,
             'failed:', ls_session-failed.
    WRITE: / ls_session-message.
    IF ls_session-failed = 0.
      LOOP AT lt_inputs INTO ls_input.
        DATA(lv_matnr) = condense( ls_input-material ).
        UPDATE zmm_mat_stg
          SET status = 'Q'
          WHERE matnr = @lv_matnr.
      ENDLOOP.
    ENDIF.
  ENDIF.
