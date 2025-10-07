```mermaid
sequenceDiagram
    Recruiter->>System: Submit job listing
    Candidate->>System: Log in or sign up, and submit CV
    System->>System: Check if CV is a good fit
    System->>Candidate: Send invite to screening interview
    System<<->>Candidate: Screening interview
    System->>System: Score candidate
    Recruiter->>System: Get candidates
    System->>Recruiter: Ranked candidate list
```

```mermaid
architecture-beta
    group system[system]
    service llm(internet)[LLM provider]


    service web-recruiter(internet)[Recruiter portal] in system
    service web-applicant(internet)[Applicant portal] in system


    service app(server)[Application server] in system
    service db(database)[Relational DB with vectors] in system
 
    web-recruiter:R -- T:app
    web-applicant:R -- L:app
    app:R -- L:db
    app:B -- T:llm
```
