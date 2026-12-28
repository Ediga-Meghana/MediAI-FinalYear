# Integration acceptance checklist — complete on your laptop

Record actual result, date and tester. Do not pre-mark PASS.

| ID | Test | Expected | Actual | Status |
|---|---|---|---|---|
| T01 | NDK source.properties | True | | NOT RUN |
| T02 | flutter analyze/test | No errors; tests pass | | NOT RUN |
| T03 | mvn test | Automated H2 integration test passes | | NOT RUN |
| T04 | health API | Both UP | | NOT RUN |
| T05 | MySQL SHOW TABLES | Six app tables + Flyway history in mediai_sprint_dev | | NOT RUN |
| T06 | Register patient/login | Real JWT and correct role | | NOT RUN |
| T07 | Wrong password | Rejected | | NOT RUN |
| T08 | Duplicate email | Rejected | | NOT RUN |
| T09 | Add medication at two times | Two scheduled doses displayed | | NOT RUN |
| T10 | Report taken, refresh | Self-reported state stored | | NOT RUN |
| T11 | Repeat report | No duplicate dose record | | NOT RUN |
| T12 | Archive | Future unreported schedule removed | | NOT RUN |
| T13 | Second patient login | First patient's meds not visible | | NOT RUN |
| T14 | Caregiver claim + view | Consent-based view | | NOT RUN |
| T15 | Reuse invitation | Rejected | | NOT RUN |
| T16 | Revoke access | Caregiver cannot reload plan | | NOT RUN |
| T17 | Disconnect USB | Network failure shown, not fake data | | NOT RUN |
| T18 | Restart backend | Data persists; login again | | NOT RUN |
| T19 | Existing mediai_db | Original 8 tables untouched | | NOT RUN |

Always use synthetic data. Do not mark safe for real patients; clinical and security validation is not performed.
