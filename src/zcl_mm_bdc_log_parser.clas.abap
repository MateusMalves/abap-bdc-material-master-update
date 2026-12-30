*&---------------------------------------------------------------------*
*& Class ZCL_MM_BDC_LOG_PARSER
*&---------------------------------------------------------------------*
*& Turns the BDCMSGCOLL table of one CALL TRANSACTION into a
*& verdict: success, error or unknown.
*&
*& This exists because batch input has no return structure.
*& A BAPI hands back BAPIRET2; a screen replay hands back
*& whatever messages the dynpros emitted, in screen order.
*& Deciding "did it save?" from that pile is a rule, and rules
*& belong in a pure class with tests - not in an IF after the
*& CALL TRANSACTION that nobody can exercise without a system.
*&
*& The rule is deliberately conservative: any 'E' or 'A'
*& message fails the row, even if an 'S' also appears (a save
*& message after an error belongs to a different LUW step).
*& No 'S' and no error is UNKNOWN, never success - silence
*& from a screen replay proves nothing.
*&---------------------------------------------------------------------*
CLASS zcl_mm_bdc_log_parser DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    CONSTANTS co_status_success TYPE c LENGTH 1 VALUE 'S'.
    CONSTANTS co_status_error   TYPE c LENGTH 1 VALUE 'E'.
    CONSTANTS co_status_unknown TYPE c LENGTH 1 VALUE 'U'.

    TYPES ty_messages TYPE STANDARD TABLE OF bdcmsgcoll
      WITH EMPTY KEY.

    TYPES: BEGIN OF ty_result,
             status        TYPE c LENGTH 1,
             success_count TYPE i,
             error_count   TYPE i,
             warning_count TYPE i,
             first_error   TYPE string,
             last_success  TYPE string,
           END OF ty_result.

    METHODS parse
      IMPORTING
        it_messages     TYPE ty_messages
      RETURNING
        VALUE(rs_result) TYPE ty_result.

    METHODS format_message
      IMPORTING
        is_message      TYPE bdcmsgcoll
      RETURNING
        VALUE(rv_text)  TYPE string.
ENDCLASS.


CLASS zcl_mm_bdc_log_parser IMPLEMENTATION.

  METHOD parse.
    rs_result-status = co_status_unknown.

    LOOP AT it_messages INTO DATA(ls_msg).
      CASE ls_msg-msgtyp.
        WHEN 'S'.
          rs_result-success_count = rs_result-success_count + 1.
          rs_result-last_success = format_message( ls_msg ).
        WHEN 'E' OR 'A'.
          rs_result-error_count = rs_result-error_count + 1.
          IF rs_result-first_error IS INITIAL.
            rs_result-first_error = format_message( ls_msg ).
          ENDIF.
        WHEN 'W'.
          rs_result-warning_count = rs_result-warning_count + 1.
        WHEN OTHERS.
          " 'I' and anything unexpected: counted nowhere,
          " decides nothing.
      ENDCASE.
    ENDLOOP.

    IF rs_result-error_count > 0.
      rs_result-status = co_status_error.
    ELSEIF rs_result-success_count > 0.
      rs_result-status = co_status_success.
    ENDIF.
  ENDMETHOD.

  METHOD format_message.
    " Message class + number + variables, as text. Resolving
    " the real text needs the message class in a system
    " (MESSAGE ... INTO), which a pure parser must not do;
    " class/number is also what you search notes with.
    rv_text = condense(
      |{ is_message-msgtyp } { is_message-msgid }| &&
      | { is_message-msgnr }: { is_message-msgv1 }| &&
      | { is_message-msgv2 } { is_message-msgv3 }| &&
      | { is_message-msgv4 }| ).
  ENDMETHOD.

ENDCLASS.
