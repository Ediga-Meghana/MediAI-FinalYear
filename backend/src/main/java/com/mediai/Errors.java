package com.mediai;
import java.util.Map;
import org.springframework.http.*;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.web.server.ResponseStatusException;
@RestControllerAdvice
public class Errors {
 @ExceptionHandler(RequestLimits.Limited.class)
 ResponseEntity<Map<String,String>> limited(RequestLimits.Limited e) {
  return ResponseEntity.status(429).header(HttpHeaders.RETRY_AFTER, Long.toString(e.seconds))
    .body(Map.of("message","Too many requests. Try again in " + e.seconds + " seconds."));
 }
 @ExceptionHandler(ResponseStatusException.class)
 ResponseEntity<Map<String,String>> status(ResponseStatusException e){return ResponseEntity.status(e.getStatusCode()).body(Map.of("message",e.getReason()==null?"Request failed":e.getReason()));}
 @ExceptionHandler(MethodArgumentNotValidException.class)
 ResponseEntity<Map<String,String>> validation(MethodArgumentNotValidException e){
  return ResponseEntity.badRequest().body(Map.of("message","Check the required fields and their formats."));
 }
 @ExceptionHandler(HttpMessageNotReadableException.class)
 ResponseEntity<Map<String,String>> malformed(){return ResponseEntity.badRequest().body(Map.of("message","Invalid request data"));}
 @ExceptionHandler(Exception.class)
 ResponseEntity<Map<String,String>> failure(Exception e) {
  // Never return exception text, SQL, rejected values, filenames or traces.
  int code = e instanceof org.springframework.web.ErrorResponse web ? web.getStatusCode().value()
          : e instanceof org.springframework.web.multipart.MultipartException ? 400 : 500;
  return ResponseEntity.status(code).body(Map.of("message",
      code == 413 ? "File exceeds the upload limit." :
      code < 500 ? "Check the request and try again." : "Request could not be completed. Please retry."));
 }
}
