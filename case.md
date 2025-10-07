# Design appraoch

- Start with the user flows
- How do we arrive at the simplest solution to meet the user flow, while allowing room for future features?
- Iterate on the design
  - How can we ensure it scales?
  - Will it perform?
  - What enhancements can be made?

# System Overview

## User flow

Assume the following user flows

### Candidate 

- Submits their CV to our system
- They receive an invite from our system for a screening interview 
  - Out of scope - how do we determine who receives the invite?
- They take the screening interview and are thanked for their time

### Recruiter

- Publishes a job listing, specifying:
  - Job title
  - Job description
  - The number of positions available
- When they log in to the Kiku platform, the recruiter sees the following for each job listing they are currently hiring for
  - A list of candidates who have applied
  - Each candidate is assigned a score based on their relevance to the job
- Assuming *n* positions are available, the top *n* candidates are recommended based on the relevance score


### Sequence

![](./sequence-1.svg)


# Data Handling

I generally choose to approach designing a system by first modelling our domain concretely. 

## Domain model

One of the principal actors in our system is the recruiter. They are responsible for creating Jobs in the system.
```
Recruiter:
  id: RecruiterId
```

Assume that a job can be in an active or inactive state. Assume also that the same job might have multiple open positions (e.g. 10 retail floor staff for Christmas season).
*Note: In this model, each job is associated with one recruiter. Multiple recruiters at an org may in real-life need to read/update the same Job.*
```
Job:
  id: JobId
  is-active: boolean
  title: string
  description: string
  positions: integer 
  owner: RecruiterId
```

Assume that candidates have their own profile in the system, and may use the same profile to apply to several jobs. So we'll keep the applications decoupled from the candidate themselves.
```
Candidate:
  id: CandidateId
  <other identifying data>
```

An instance of a job application is identified by the candidate who applied and the job they applied to. It also includes their screening transcript and CV.
```
JobApplication:
  id: JobApplicationId
  candidate: CandidateId
  job: JobId
  transcript: Optional[url]
  cv: url
  state: Or[Accepted, Rejected, Pending]
  score-state: Or[TranscriptNotSubmitted, Pending, Complete]
  score: Optional[integer]
```

Due to the relationships between JobApplication, Candidate and Job, they are well suited for storage in a **relational database**. That will allow us to easily create and query each of these objects as needed.

---

Transcripts and CVs are in this case modelled as URLs where the data is stored externally. They can however be modelled concretely as:

```
Message:
  text: string
  timestamp: datetime
  sender: Or[Agent, User]

Transcript:
  time-start: datetime
  time-end: datetime
  conversation: List[Message]  
```

A transcript is a list of messages with a sender and timestamp.

```
CV:
  experience: List[Experience]
  education: List[Education]
  etc...
```

A CV contains structured fields for experience, education and so on. For the sake of this case study I've left out modelling each of those fields individually.

These data structures lend themselves well to storage in a serialisation format like JSON or protobuf.

## How the data is accessed 

### Relational data
Let's go through our models and see how they are used in the system

- **Job**. A `Job` is created by the recruiters. 
- **Candidate**. This object is created when an applicant signs up to the system. They are identified with a unique id.
- **JobApplication**. This object is created when an applicant initially submits their CV. Once they have completed their screening interview, the transcript field is populated. If they are accepted or rejected, then the state field is updated to reflect that. Once the candidate submits their transcript, the `score-state` is set to `Pending`, and our 'evaluation system' assigns a score moving the state to `Complete`.

These interactions imply the following 'endpoints'. For these endpoints we'll assume clients are authenticated and the system is responsible for populating fields like the user's ID.

**Jobs**
```
CreateJob(title: string, description: string, positions: int): JobId
UpdateJob(id: JobId, title: string, description: string, positions: int)
GetJob(id: JobId): Job
```

**Candidates**
```
Signup(name, email, etc): CandidateId
```

**Applications**
```
ApplyForJob(jobId: JobId, cv: url): JobApplicationId
SubmitTranscript(jobApplicationId: JobApplicationId, transcript: url)
UpdateApplicationStatus(jobApplicationId: JobApplicationId, state: Or[Accepted, Rejected])
UpdateApplicationScore(jobApplicationId: JobApplicationId, score: integer)
```

A crucial interaction we have not yet covered is retrieving a list of candidates for a certain job, ranked by relevance. We assume that our system will assign a score to each candidate as soon as they've completed the screening interview (i.e. `SubmitTranscript`). Then it will be trivial query to retrieve that sorted list. We'll define a new endpoint for that.

```
GetSortedApplicationsByJob(jobId: JobId): List[Tuple[JobApplication, Candidate]]  
```

### CV and Transcript data

One design decision here is to store CVs and transcripts externally from the database. This is based on two considerations:

- I assume that these will be handled by an external service (not necessarily 3rd party!) that for example provide chat-like interfaces for the screening, or CV parsing.
- The access patterns are different for these pieces of data - these are used to evaluate applicants rather then as inputs to state changes like those described in the above endpoints.

This brings us to the next section.

# Matching Logic

We can divide our matching logic into two phases - one that screens for hard requirements and another for soft requirements.

## Screening based on hard requirements
Based on the initial application (`ApplyForJob`) and how the job is configured by the recruiter, we can immediately make some decisions, for example

- Does the candidate meet visa/work-permit requirements?
- Is the candidate qualified? For example - do they have the necessary licenses/permits to work in the field? E.g. forklift license etc.
- Do they have the minimum number of years of required experience?

These are simple questions to answer and can be modelled as a set of booleans. We need to append an extra field to our JobApplication and Job model to reflect these requirements:

```
HardRequirement:
  description: string
  met: boolean
```

By specifying these 'hard-requirements' up-front, recruiters can get more immediate feedback on whether applicants are eligible, and we can avoid more expensive processes that screen the candidates eligibility.

## Screening based on soft requirements

Once a transcript is submitted, we can further screen the candidate based on soft requirements. Since the requirements here are a little more difficult to define concretely an LLM model is well suited to evaluate candidates based on the transcript. We can submit the transcript along with the CV and job description to a third party service like OpenAI along with a clever prompt to evaluate the user's relevance to the job.

There are a couple potential approaches to this:

- Have our model immediately provide a numeric score for each job application out of 100. In this case, the score could be calculated as part of the transcript output by prompting the model appropriately.
- Do something clever so that all candidates are ranked in relation to one another rather than in isolation.
  - For example: get the model to generate an embedding which we'll store in a vector database. The top-n candidates are ranked on semantic proximity to the job description.
  - In this case, having a `score` field for each candidate may not make sense, as score will be based on vector similarity. Instead, we might add a field on each Job and JobApplication named `embedding` which is used for semantic similarity queries.

# Architecture

For this case, I suggest a typical technical architecture for a front-end web application, with a backend application layer that performs the data-wrangling and asynchronous tasks.

![](sequence-2.svg)

Web layer 

- Our web layer includes two separate front-ends, catering for recruiters and for candidates. Our web layer communicates with the Application layer, which performs the heavy lifting and data-wrangling. 
- I would suggest a framework like react with a lot of community support and open-source components. There are also many react developers out there.

Application layer

- When building for long-term maintainability and extensibility, I generally prefer strong, machine-readable contracts, so typically choose gRPC or an OpenAPI-generated server for serving the application layer.
- The application layer is responsible for:
  - Maintaining conversation state with the LLM during the screening interview
  - Making calls to our LLM provider for summarisation and embedding services and subsequently storing them in the vector DB
  - Handling the API calls described above

Storage layer

- Relational DB (with a vector extension?)


# Scalability

- **In the application layer**
  - How we scale depends on how we deploy. To begin with, I suggest deploying containers to a managed container orchestration service to keep operations as simple as possible and to stay resillient to outages.
  - Our application serves relatively simple and stateless endpoints so is well suited to being built statelessly, meaning it can scale horizontally. This would require a load balancer or proxy to distribute traffic across multiple instances.

- **In the storage layer**
  - If the need arises, a database like postgres is able to scale horizontally, however in most cases I suggest scaling vertically as running a database in a clustered or replicated setup adds significant complexity and operational overhead.

- **External Providers**
  - We can expect thousands of applicants for each job. Our costs are also impacted as each applicant who is not screened out by hard-requirements is sent for a screening and evaluation with the LLM where cost is typically correlated with token consumption.
  

# Evaluation and extensions

There are various aspects to evaluate in this system. 

## Scoring performance
- Are recruiters happy with the recommendations they get from our AI assistant?
- Do candidates feel like the scores they receive appropraitely reflect their eligibility for the job?

In these cases, it might be worth considering allowing the recruiters to provide feedback as part of the user-flows. That feedback could be fed back in to the LLM to alter how candidates are ranked. For example, a recruiter sees a candidate they like, but received a low score from the automated system. Natural language input can be a valuable signal here.
One approach here is to introduce an additional input for the LLM in the form of 'feedback' for candidates, which forms part of their assessment. This involves altering the `JobApplication` model to include a feedback field.

```
JobApplication:
  ...
  feedback: Optional[string]
```

Additionally, more 'general' feedback could be provided by the recruiter - e.g. 'I like to see candidates who...'. This feedback can be similarly appended to the job itself.

```
Job:
  additionalFeedback: Optional[string]
```
 

## User experience
- Is our system converting applicants into hires?
  - In this case, instrumenting our application and building analytics around the number of fulfilled positions will give us valuable insight into whether applicants and recruiters are happy with the system. For example, we could assess the mean time to complete the screening interview.
- Does it actually make the lives of recruiters easier, or is it adding overhead?
  - This is a little more difficult to assess from a purely engineering standpoint. It requires working closely with the customer to understand whether they've accrued efficiency and productivty through our system.

## System performance
- Is the system responding quick enough? Where are there bottlenecks?
  - Answering this question involves instrumenting the application. Frameworks like OpenTelemetry can be used for collecting metrics, traces and logs to understand where the system might be bottlenecking.

