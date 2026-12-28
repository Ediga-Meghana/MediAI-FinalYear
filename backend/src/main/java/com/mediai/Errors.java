package com.mediai;
import java.util.Map;
import org.springframework.http.*;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.web.server.ResponseStatusException;
@RestControllerAdvice
public class Errors {
 @ExceptionHandler(ResponseStatusException.class)
 ResponseEntity<Map<String,String>> status(ResponseStatusException e){return ResponseEntity.status(e.getStatusCode()).body(Map.of("message",e.getReason()==null?"Request failed":e.getReason()));}
 @ExceptionHandler(MethodArgumentNotValidException.class)
 ResponseEntity<Map<String,String>> validation(MethodArgumentNotValidException e){
  var field=e.getBindingResult().getFieldError();
  return ResponseEntity.badRequest().body(Map.of("message",field==null?"Check the form":field.getField()+": "+field.getDefaultMessage()));
 }
 @ExceptionHandler(HttpMessageNotReadableException.class)
 ResponseEntity<Map<String,String>> malformed(){return ResponseEntity.badRequest().body(Map.of("message","Invalid request data"));}
}
