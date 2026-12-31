package com.mediai;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.context.annotation.Bean;
import java.time.Clock;
@SpringBootApplication
public class MediaiApplication {
 @Bean Clock doseClock() { return Clock.systemUTC(); }
 public static void main(String[] args) { SpringApplication.run(MediaiApplication.class,args); }
}
