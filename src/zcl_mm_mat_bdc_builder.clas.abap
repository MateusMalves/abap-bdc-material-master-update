*&---------------------------------------------------------------------*
*& Class ZCL_MM_MAT_BDC_BUILDER
*&---------------------------------------------------------------------*
*& Builds the BDCDATA table for one MM02 basic-data change, and
*& validates the input before any screen is touched.
*&
*& Batch input is screen automation: the "API" is a sequence of
*& dynpros and field values, recorded with SHDB and replayed by
*& the kernel. That makes the screen mapping the fragile part -
*& a new view, a user default or a release change can move a
*& field and the whole sequence breaks. So the mapping lives
*& here, in constants and one BUILD method, isolated from
*& validation and from execution (ZCL_MM_MAT_BDC_RUNNER).
*& Re-recording in a real system means changing constants in
*& this class, not hunting field names through a report.
*&
*& Two classic BDC traps are handled on purpose:
*&  - Field values are character, and they go through screen
*&    conversion. A weight written with the wrong decimal
*&    notation (user profile in SU01) is silently misread, so
*&    FORMAT_WEIGHT always emits a decimal point and the
*&    session user must be set to point notation (README).
*&  - Everything is validated before the first CALL
*&    TRANSACTION. A batch that half-applies and then dies on
*&    row 400 is worse than a batch that refuses to start.
*&---------------------------------------------------------------------*
CLASS zcl_mm_mat_bdc_builder DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    CONSTANTS co_severity_error   TYPE c LENGTH 1 VALUE 'E'.
    CONSTANTS co_severity_warning TYPE c LENGTH 1 VALUE 'W'.

    " Screen mapping, as recorded for MM02 basic data 1.
    " Confirm with SHDB in the target release before use:
    " the view-selection index assumes basic data 1 is the
    " first selectable view for the session user.
    CONSTANTS co_program       TYPE string VALUE 'SAPLMGMM'.
    CONSTANTS co_dynpro_init   TYPE string VALUE '0060'.
    CONSTANTS co_dynpro_views  TYPE string VALUE '0070'.
    CONSTANTS co_dynpro_basic  TYPE string VALUE '4004'.
    CONSTANTS co_field_matnr   TYPE string VALUE 'RMMG1-MATNR'.
    CONSTANTS co_field_view    TYPE string
      VALUE 'MSICHTAUSW-KZSEL(01)'.
    CONSTANTS co_field_maktx   TYPE string VALUE 'MAKT-MAKTX'.
    CONSTANTS co_field_brgew   TYPE string VALUE 'MARA-BRGEW'.
    CONSTANTS co_field_gewei   TYPE string VALUE 'MARA-GEWEI'.
    CONSTANTS co_okcode_enter  TYPE string VALUE '=ENTR'.
    CONSTANTS co_okcode_save   TYPE string VALUE '=BU'.

    CONSTANTS co_max_matnr_len TYPE i VALUE 18.
    CONSTANTS co_max_maktx_len TYPE i VALUE 40.
    CONSTANTS co_allowed_units TYPE string VALUE 'KG G LB OZ'.

    TYPES: BEGIN OF ty_input,
             material     TYPE string,
             description  TYPE string,
             gross_weight TYPE p LENGTH 8 DECIMALS 3,
             weight_unit  TYPE string,
           END OF ty_input.
    TYPES ty_inputs TYPE STANDARD TABLE OF ty_input
      WITH EMPTY KEY.

    TYPES: BEGIN OF ty_finding,
             severity TYPE c LENGTH 1,
             rule_id  TYPE string,
             material TYPE string,
             message  TYPE string,
           END OF ty_finding.
    TYPES ty_findings TYPE STANDARD TABLE OF ty_finding
      WITH EMPTY KEY.

    TYPES ty_bdcdata TYPE STANDARD TABLE OF bdcdata
      WITH EMPTY KEY.

    METHODS validate
      IMPORTING
        it_inputs          TYPE ty_inputs
      RETURNING
        VALUE(rt_findings) TYPE ty_findings.

    METHODS has_error
      IMPORTING
        it_findings     TYPE ty_findings
      RETURNING
        VALUE(rv_error) TYPE abap_bool.

    " Assumes a validated input. Only fields actually being
    " changed are put on the screen: an empty description
    " means "keep the current one", never "clear it".
    METHODS build
      IMPORTING
        is_input         TYPE ty_input
      RETURNING
        VALUE(rt_bdcdata) TYPE ty_bdcdata.

    METHODS format_weight
      IMPORTING
        iv_weight       TYPE p
      RETURNING
        VALUE(rv_value) TYPE string.

  PRIVATE SECTION.
    METHODS append_screen
      IMPORTING
        iv_dynpro  TYPE string
      CHANGING
        ct_bdcdata TYPE ty_bdcdata.

    METHODS append_field
      IMPORTING
        iv_name    TYPE string
        iv_value   TYPE string
      CHANGING
        ct_bdcdata TYPE ty_bdcdata.

    METHODS add_finding
      IMPORTING
        iv_rule_id  TYPE string
        is_input    TYPE ty_input
        iv_message  TYPE string
      CHANGING
        ct_findings TYPE ty_findings.
ENDCLASS.


CLASS zcl_mm_mat_bdc_builder IMPLEMENTATION.

  METHOD validate.
    DATA lt_seen TYPE STANDARD TABLE OF string WITH EMPTY KEY.

    LOOP AT it_inputs INTO DATA(ls_input).
      DATA(lv_material) = condense( ls_input-material ).
      DATA(lv_desc) = condense( ls_input-description ).
      DATA(lv_unit) = to_upper( condense( ls_input-weight_unit ) ).

      IF lv_material IS INITIAL.
        add_finding(
          EXPORTING iv_rule_id = 'MATNR_EMPTY'
                    is_input  = ls_input
                    iv_message = 'Material number is required'
          CHANGING ct_findings = rt_findings ).
      ELSEIF strlen( lv_material ) > co_max_matnr_len.
        add_finding(
          EXPORTING iv_rule_id = 'MATNR_TOO_LONG'
                    is_input  = ls_input
                    iv_message = 'Material number longer than 18'
          CHANGING ct_findings = rt_findings ).
      ENDIF.

      IF strlen( lv_desc ) > co_max_maktx_len.
        add_finding(
          EXPORTING iv_rule_id = 'DESC_TOO_LONG'
                    is_input  = ls_input
                    iv_message = 'Description longer than 40 chars'
          CHANGING ct_findings = rt_findings ).
      ENDIF.

      IF ls_input-gross_weight < 0.
        add_finding(
          EXPORTING iv_rule_id = 'WEIGHT_NEGATIVE'
                    is_input  = ls_input
                    iv_message = 'Gross weight cannot be negative'
          CHANGING ct_findings = rt_findings ).
      ENDIF.

      " Weight and unit are a pair: one without the other
      " would either be ignored by the screen or change the
      " meaning of the weight already stored.
      IF ( ls_input-gross_weight > 0 AND lv_unit IS INITIAL )
        OR ( ls_input-gross_weight = 0 AND lv_unit IS NOT INITIAL ).
        add_finding(
          EXPORTING iv_rule_id = 'WEIGHT_UNIT_PAIR'
                    is_input  = ls_input
                    iv_message = 'Weight and unit must come together'
          CHANGING ct_findings = rt_findings ).
      ENDIF.

      IF lv_unit IS NOT INITIAL
        AND NOT contains( val = | { co_allowed_units } |
                          sub = | { lv_unit } | ).
        add_finding(
          EXPORTING iv_rule_id = 'UNIT_NOT_ALLOWED'
                    is_input  = ls_input
                    iv_message = |Unit { lv_unit } not allowed|
          CHANGING ct_findings = rt_findings ).
      ENDIF.

      IF lv_desc IS INITIAL AND ls_input-gross_weight = 0.
        add_finding(
          EXPORTING iv_rule_id = 'NO_CHANGE'
                    is_input  = ls_input
                    iv_message = 'Nothing to change for material'
          CHANGING ct_findings = rt_findings ).
      ENDIF.

      " The staging source must be unique per material. Two
      " rows for the same material in one batch make the
      " final state depend on processing order - refuse it
      " instead of letting the last row silently win.
      IF lv_material IS NOT INITIAL.
        IF line_exists( lt_seen[ table_line = lv_material ] ).
          add_finding(
            EXPORTING iv_rule_id = 'DUPLICATE_MATERIAL'
                      is_input  = ls_input
                      iv_message = 'Material appears more than once'
            CHANGING ct_findings = rt_findings ).
        ELSE.
          APPEND lv_material TO lt_seen.
        ENDIF.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD has_error.
    rv_error = xsdbool(
      line_exists( it_findings[ severity = co_severity_error ] ) ).
  ENDMETHOD.

  METHOD build.
    " Initial screen: which material.
    append_screen( EXPORTING iv_dynpro  = co_dynpro_init
                            CHANGING ct_bdcdata = rt_bdcdata ).
    append_field( EXPORTING iv_name  = co_field_matnr
                            iv_value = condense( is_input-material )
                  CHANGING ct_bdcdata = rt_bdcdata ).
    append_field( EXPORTING iv_name  = 'BDC_OKCODE'
                            iv_value = co_okcode_enter
                  CHANGING ct_bdcdata = rt_bdcdata ).

    " View selection: basic data 1 only. Client-level data,
    " so no organisational-levels screen follows.
    append_screen( EXPORTING iv_dynpro  = co_dynpro_views
                            CHANGING ct_bdcdata = rt_bdcdata ).
    append_field( EXPORTING iv_name  = co_field_view
                            iv_value = 'X'
                  CHANGING ct_bdcdata = rt_bdcdata ).
    append_field( EXPORTING iv_name  = 'BDC_OKCODE'
                            iv_value = co_okcode_enter
                  CHANGING ct_bdcdata = rt_bdcdata ).

    " Basic data 1: only the fields being changed, then save.
    append_screen( EXPORTING iv_dynpro  = co_dynpro_basic
                            CHANGING ct_bdcdata = rt_bdcdata ).
    DATA(lv_desc) = condense( is_input-description ).
    IF lv_desc IS NOT INITIAL.
      append_field( EXPORTING iv_name  = co_field_maktx
                              iv_value = lv_desc
                    CHANGING ct_bdcdata = rt_bdcdata ).
    ENDIF.
    IF is_input-gross_weight > 0.
      append_field(
        EXPORTING iv_name  = co_field_brgew
                  iv_value = format_weight( is_input-gross_weight )
        CHANGING ct_bdcdata = rt_bdcdata ).
      append_field(
        EXPORTING iv_name  = co_field_gewei
                  iv_value = to_upper(
                               condense( is_input-weight_unit ) )
        CHANGING ct_bdcdata = rt_bdcdata ).
    ENDIF.
    append_field( EXPORTING iv_name  = 'BDC_OKCODE'
                            iv_value = co_okcode_save
                  CHANGING ct_bdcdata = rt_bdcdata ).
  ENDMETHOD.

  METHOD format_weight.
    " Manual formatting on purpose: WRITE ... TO would use
    " the session user's decimal notation, which is exactly
    " the ambiguity BDC field values suffer from. The screen
    " must receive a decimal point, always.
    DATA(lv_int) = trunc( iv_weight ).
    DATA(lv_frac) = round( val = ( iv_weight - lv_int ) * 1000
                           dec = 0 ).
    IF lv_frac = 1000.
      lv_int = lv_int + 1.
      lv_frac = 0.
    ENDIF.
    DATA lv_frac_n TYPE n LENGTH 3.
    lv_frac_n = lv_frac.
    rv_value = |{ lv_int }.{ lv_frac_n }|.
  ENDMETHOD.

  METHOD append_screen.
    APPEND VALUE #( program  = co_program
                    dynpro   = iv_dynpro
                    dynbegin = 'X' ) TO ct_bdcdata.
  ENDMETHOD.

  METHOD append_field.
    APPEND VALUE #( fnam = iv_name
                    fval = iv_value ) TO ct_bdcdata.
  ENDMETHOD.

  METHOD add_finding.
    APPEND VALUE #( severity = co_severity_error
                    rule_id  = iv_rule_id
                    material = condense( is_input-material )
                    message  = iv_message ) TO ct_findings.
  ENDMETHOD.

ENDCLASS.
