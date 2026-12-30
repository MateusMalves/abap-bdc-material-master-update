*&---------------------------------------------------------------------*
*& ABAP Unit tests for ZCL_MM_BDC_LOG_PARSER.
*& Not executed in this environment (no SAP system).
*&---------------------------------------------------------------------*
CLASS ltcl_bdc_log_parser DEFINITION FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    DATA mo_cut TYPE REF TO zcl_mm_bdc_log_parser.

    METHODS setup.
    METHODS success_message_means_success FOR TESTING.
    METHODS error_beats_success FOR TESTING.
    METHODS abort_is_error FOR TESTING.
    METHODS warning_only_is_unknown FOR TESTING.
    METHODS empty_log_is_unknown FOR TESTING.
    METHODS first_error_is_kept FOR TESTING.
ENDCLASS.


CLASS ltcl_bdc_log_parser IMPLEMENTATION.

  METHOD setup.
    mo_cut = NEW #( ).
  ENDMETHOD.

  METHOD success_message_means_success.
    DATA(ls_result) = mo_cut->parse( VALUE #(
      ( msgtyp = 'S' msgid = 'M3' msgnr = '802'
        msgv1 = 'MAT-1000' ) ) ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-status
      exp = 'S' ).
  ENDMETHOD.

  METHOD error_beats_success.
    DATA(ls_result) = mo_cut->parse( VALUE #(
      ( msgtyp = 'E' msgid = 'M3' msgnr = '305' )
      ( msgtyp = 'S' msgid = 'M3' msgnr = '802' ) ) ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-status
      exp = 'E' ).
  ENDMETHOD.

  METHOD abort_is_error.
    DATA(ls_result) = mo_cut->parse( VALUE #(
      ( msgtyp = 'A' msgid = '00' msgnr = '341' ) ) ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-status
      exp = 'E' ).
  ENDMETHOD.

  METHOD warning_only_is_unknown.
    DATA(ls_result) = mo_cut->parse( VALUE #(
      ( msgtyp = 'W' msgid = 'M3' msgnr = '100' ) ) ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-status
      exp = 'U' ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-warning_count
      exp = 1 ).
  ENDMETHOD.

  METHOD empty_log_is_unknown.
    DATA(ls_result) = mo_cut->parse( VALUE #( ) ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-status
      exp = 'U' ).
  ENDMETHOD.

  METHOD first_error_is_kept.
    DATA(ls_result) = mo_cut->parse( VALUE #(
      ( msgtyp = 'E' msgid = 'M3' msgnr = '305'
        msgv1 = 'MAT-1000' )
      ( msgtyp = 'E' msgid = 'M3' msgnr = '306' ) ) ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-error_count
      exp = 2 ).
    cl_abap_unit_assert=>assert_true(
      xsdbool( ls_result-first_error CS '305' ) ).
  ENDMETHOD.

ENDCLASS.
