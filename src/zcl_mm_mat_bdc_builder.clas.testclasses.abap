*&---------------------------------------------------------------------*
*& ABAP Unit tests for ZCL_MM_MAT_BDC_BUILDER.
*& The screen sequence and every validation rule are proven
*& here, with no MM02 and no staging table. Not executed in
*& this environment (no SAP system) - see README.
*&---------------------------------------------------------------------*
CLASS ltcl_mat_bdc_builder DEFINITION FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    DATA mo_cut TYPE REF TO zcl_mm_mat_bdc_builder.

    METHODS setup.
    METHODS valid_input_is_clean FOR TESTING.
    METHODS empty_material_blocks FOR TESTING.
    METHODS long_material_blocks FOR TESTING.
    METHODS long_description_blocks FOR TESTING.
    METHODS negative_weight_blocks FOR TESTING.
    METHODS weight_without_unit_blocks FOR TESTING.
    METHODS unit_without_weight_blocks FOR TESTING.
    METHODS unknown_unit_blocks FOR TESTING.
    METHODS no_change_blocks FOR TESTING.
    METHODS duplicate_material_blocks FOR TESTING.
    METHODS build_screen_sequence FOR TESTING.
    METHODS build_only_changed_fields FOR TESTING.
    METHODS build_weight_and_unit FOR TESTING.
    METHODS format_weight_decimal_point FOR TESTING.
    METHODS format_weight_rounding_carry FOR TESTING.

    METHODS input
      RETURNING
        VALUE(rs_input) TYPE zcl_mm_mat_bdc_builder=>ty_input.
    METHODS has_rule
      IMPORTING
        it_findings    TYPE zcl_mm_mat_bdc_builder=>ty_findings
        iv_rule_id     TYPE string
      RETURNING
        VALUE(rv_found) TYPE abap_bool.
    METHODS field_value
      IMPORTING
        it_bdcdata     TYPE zcl_mm_mat_bdc_builder=>ty_bdcdata
        iv_name        TYPE string
      RETURNING
        VALUE(rv_value) TYPE string.
ENDCLASS.


CLASS ltcl_mat_bdc_builder IMPLEMENTATION.

  METHOD setup.
    mo_cut = NEW #( ).
  ENDMETHOD.

  METHOD input.
    rs_input = VALUE #( material     = 'MAT-1000'
                        description  = 'Steel bolt M8'
                        gross_weight = '1.250'
                        weight_unit  = 'KG' ).
  ENDMETHOD.

  METHOD has_rule.
    rv_found = xsdbool(
      line_exists( it_findings[ rule_id = iv_rule_id ] ) ).
  ENDMETHOD.

  METHOD field_value.
    READ TABLE it_bdcdata INTO DATA(ls_line)
      WITH KEY fnam = iv_name.
    IF sy-subrc = 0.
      rv_value = ls_line-fval.
    ENDIF.
  ENDMETHOD.

  METHOD valid_input_is_clean.
    DATA(lt_findings) = mo_cut->validate( VALUE #( ( input( ) ) ) ).
    cl_abap_unit_assert=>assert_initial( lt_findings ).
  ENDMETHOD.

  METHOD empty_material_blocks.
    DATA(ls_input) = input( ).
    ls_input-material = ''.
    DATA(lt_findings) = mo_cut->validate( VALUE #( ( ls_input ) ) ).
    cl_abap_unit_assert=>assert_true(
      has_rule( it_findings = lt_findings
                iv_rule_id  = 'MATNR_EMPTY' ) ).
  ENDMETHOD.

  METHOD long_material_blocks.
    DATA(ls_input) = input( ).
    ls_input-material = '1234567890123456789'.
    DATA(lt_findings) = mo_cut->validate( VALUE #( ( ls_input ) ) ).
    cl_abap_unit_assert=>assert_true(
      has_rule( it_findings = lt_findings
                iv_rule_id  = 'MATNR_TOO_LONG' ) ).
  ENDMETHOD.

  METHOD long_description_blocks.
    DATA(ls_input) = input( ).
    ls_input-description =
      '12345678901234567890123456789012345678901'.
    DATA(lt_findings) = mo_cut->validate( VALUE #( ( ls_input ) ) ).
    cl_abap_unit_assert=>assert_true(
      has_rule( it_findings = lt_findings
                iv_rule_id  = 'DESC_TOO_LONG' ) ).
  ENDMETHOD.

  METHOD negative_weight_blocks.
    DATA(ls_input) = input( ).
    ls_input-gross_weight = '-1'.
    DATA(lt_findings) = mo_cut->validate( VALUE #( ( ls_input ) ) ).
    cl_abap_unit_assert=>assert_true(
      has_rule( it_findings = lt_findings
                iv_rule_id  = 'WEIGHT_NEGATIVE' ) ).
  ENDMETHOD.

  METHOD weight_without_unit_blocks.
    DATA(ls_input) = input( ).
    ls_input-weight_unit = ''.
    DATA(lt_findings) = mo_cut->validate( VALUE #( ( ls_input ) ) ).
    cl_abap_unit_assert=>assert_true(
      has_rule( it_findings = lt_findings
                iv_rule_id  = 'WEIGHT_UNIT_PAIR' ) ).
  ENDMETHOD.

  METHOD unit_without_weight_blocks.
    DATA(ls_input) = input( ).
    ls_input-gross_weight = 0.
    DATA(lt_findings) = mo_cut->validate( VALUE #( ( ls_input ) ) ).
    cl_abap_unit_assert=>assert_true(
      has_rule( it_findings = lt_findings
                iv_rule_id  = 'WEIGHT_UNIT_PAIR' ) ).
  ENDMETHOD.

  METHOD unknown_unit_blocks.
    DATA(ls_input) = input( ).
    ls_input-weight_unit = 'TO'.
    DATA(lt_findings) = mo_cut->validate( VALUE #( ( ls_input ) ) ).
    cl_abap_unit_assert=>assert_true(
      has_rule( it_findings = lt_findings
                iv_rule_id  = 'UNIT_NOT_ALLOWED' ) ).
  ENDMETHOD.

  METHOD no_change_blocks.
    DATA(ls_input) = input( ).
    ls_input-description = ''.
    ls_input-gross_weight = 0.
    ls_input-weight_unit = ''.
    DATA(lt_findings) = mo_cut->validate( VALUE #( ( ls_input ) ) ).
    cl_abap_unit_assert=>assert_true(
      has_rule( it_findings = lt_findings
                iv_rule_id  = 'NO_CHANGE' ) ).
  ENDMETHOD.

  METHOD duplicate_material_blocks.
    DATA(lt_findings) = mo_cut->validate(
      VALUE #( ( input( ) ) ( input( ) ) ) ).
    cl_abap_unit_assert=>assert_true(
      has_rule( it_findings = lt_findings
                iv_rule_id  = 'DUPLICATE_MATERIAL' ) ).
  ENDMETHOD.

  METHOD build_screen_sequence.
    DATA(lt_bdcdata) = mo_cut->build( input( ) ).
    " Three screens, in order: 0060 -> 0070 -> 4004.
    DATA lt_dynpros TYPE STANDARD TABLE OF string
      WITH EMPTY KEY.
    LOOP AT lt_bdcdata INTO DATA(ls_line)
      WHERE dynbegin = 'X'.
      APPEND ls_line-dynpro TO lt_dynpros.
    ENDLOOP.
    cl_abap_unit_assert=>assert_equals(
      act = lt_dynpros
      exp = VALUE string_table( ( `0060` ) ( `0070` ) ( `4004` ) ) ).
    " Last action is save.
    DATA(ls_last) = lt_bdcdata[ lines( lt_bdcdata ) ].
    cl_abap_unit_assert=>assert_equals(
      act = ls_last-fval
      exp = '=BU' ).
  ENDMETHOD.

  METHOD build_only_changed_fields.
    DATA(ls_input) = input( ).
    ls_input-gross_weight = 0.
    ls_input-weight_unit = ''.
    DATA(lt_bdcdata) = mo_cut->build( ls_input ).
    cl_abap_unit_assert=>assert_equals(
      act = field_value( it_bdcdata = lt_bdcdata
                         iv_name    = 'MAKT-MAKTX' )
      exp = 'Steel bolt M8' ).
    " Weight not being changed: field stays off the screen,
    " so the stored value is kept, not cleared.
    cl_abap_unit_assert=>assert_initial(
      field_value( it_bdcdata = lt_bdcdata
                   iv_name    = 'MARA-BRGEW' ) ).
  ENDMETHOD.

  METHOD build_weight_and_unit.
    DATA(lt_bdcdata) = mo_cut->build( input( ) ).
    cl_abap_unit_assert=>assert_equals(
      act = field_value( it_bdcdata = lt_bdcdata
                         iv_name    = 'MARA-BRGEW' )
      exp = '1.250' ).
    cl_abap_unit_assert=>assert_equals(
      act = field_value( it_bdcdata = lt_bdcdata
                         iv_name    = 'MARA-GEWEI' )
      exp = 'KG' ).
    cl_abap_unit_assert=>assert_equals(
      act = field_value( it_bdcdata = lt_bdcdata
                         iv_name    = 'RMMG1-MATNR' )
      exp = 'MAT-1000' ).
  ENDMETHOD.

  METHOD format_weight_decimal_point.
    cl_abap_unit_assert=>assert_equals(
      act = mo_cut->format_weight( '12.5' )
      exp = '12.500' ).
    cl_abap_unit_assert=>assert_equals(
      act = mo_cut->format_weight( '0.075' )
      exp = '0.075' ).
  ENDMETHOD.

  METHOD format_weight_rounding_carry.
    cl_abap_unit_assert=>assert_equals(
      act = mo_cut->format_weight( '1.9999' )
      exp = '2.000' ).
  ENDMETHOD.

ENDCLASS.
