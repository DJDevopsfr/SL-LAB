# AWS DevOps Capstone – Automated CI/CD Pipeline for React & Node.js on Amazon ECS

A hands-on AWS Cloud and DevOps project that automates the build and deployment of a containerised full-stack application on Amazon ECS. The application consists of a React frontend served by Nginx and a Node.js/Express backend that returns the current UTC time.

**Project context:** Cloud Computing & DevOps training, Purdue University / Simplilearn (2026). This project demonstrates practical learning in cloud infrastructure, containerisation and continuous delivery.

## Project objectives

- Automate application delivery whenever the source code changes in GitHub.
- Build and version frontend and backend Docker images independently.
- Deploy both application components to Amazon ECS through a CI/CD pipeline.
- Keep the backend private and expose the application through a public Application Load Balancer (ALB).
- Validate an end-to-end deployment and application upgrade from v1 to v2.

## Architecture

### CI/CD pipeline

```mermaid
flowchart LR
    GH[GitHub - main] -->|Code change| CP[AWS CodePipeline]
    CP --> CB[AWS CodeBuild]
    CB -->|Push versioned images| ECR[(Amazon ECR - capstone)]
    CB -->|Image definition artifacts| FEDeploy[Frontend deploy action]
    CB -->|Image definition artifacts| BEDeploy[Backend deploy action]
    FEDeploy --> FE[Amazon ECS - Frontend service]
    BEDeploy --> BE[Amazon ECS - Backend service]
    ECR -.->|Pull image| FE
    ECR -.->|Pull image| BE
```

### Application architecture

```mermaid
flowchart LR
    User[User browser] --> ALB[Public Application Load Balancer]
    ALB -->|Port 80| FE[React frontend / Nginx on ECS]
    FE -->|Private request - port 3001| BE[Node.js / Express on ECS]
    BE --> API[UTC time API]
```

The frontend makes relative requests to `/api/time`. Nginx forwards `/api/*` to the URL defined by `BACKEND_URL`. The browser does not need to know the backend's private address, and browser requests use the same origin. On ECS, a stable private backend address can be provided by ECS Service Connect or AWS Cloud Map.

## Technology stack

| Technology | Purpose |
| --- | --- |
| React.js / Vite | Frontend application and local development |
| Node.js / Express | Backend REST API |
| Nginx | Serves the frontend and proxies API requests |
| Docker / Docker Compose | Image builds and local multi-container testing |
| GitHub | Source control |
| AWS CodePipeline | Orchestration of Source, Build and Deploy stages |
| AWS CodeBuild | Automated Docker builds with `buildspec.yml` |
| Amazon ECR | Container image registry |
| Amazon ECS | Frontend and backend container services |
| Elastic Load Balancing (ALB) | Public entry point and frontend health checks |
| YAML / JSON | Build configuration and ECS deployment artifacts |

## Repository structure

```text
react-node-ecs-v2/
├── backend/              # Node.js / Express application
│   ├── Dockerfile
│   ├── package.json
│   └── server.js
├── frontend/             # React / Vite application and Nginx configuration
├── buildspec.yml         # CodeBuild configuration
├── docker-compose.yml    # Local container environment
└── README.md
```

## Run locally

### Prerequisites

- Git
- Docker with Docker Compose v2
- Node.js and npm (only for local development without Docker)

### Option 1 – Docker Compose

```bash
git clone https://github.com/DJDevopsfr/SL-LAB.git
cd SL-LAB/Aws-Repo/CapstoneProject/react-node-ecs-v2
docker compose up --build
```

Open [http://localhost:3000](http://localhost:3000) in a browser.

| Service | Local address | Container port |
| --- | --- | --- |
| Frontend | `http://localhost:3000` | 80 |
| Backend | `http://localhost:3001` | 3001 |

Docker Compose sets `BACKEND_URL=http://backend:3001` for the frontend container.

Validate the API and health endpoints:

```bash
curl http://localhost:3000/api/time
curl http://localhost:3001/health
```

The first command should return JSON containing the current UTC time; the second should return `ok`.

Stop the local environment when finished:

```bash
docker compose down
```

### Option 2 – Local development with npm

In one terminal, from the project directory:

```bash
cd backend
npm install
npm start
```

In another terminal, from the project directory:

```bash
cd frontend
npm install
npm run dev
```

Open [http://localhost:5173](http://localhost:5173). Vite proxies `/api` requests to the local backend on port `3001`.

## AWS deployment setup

The repository contains application code and build configuration. The following steps describe the AWS resources and pipeline configuration needed to reproduce the project; they are not an automated infrastructure provisioning script.

### 1. Prepare AWS resources

- Use an AWS account, a VPC, suitable subnets and security groups.
- Create an ECR repository named `capstone` (the current buildspec defaults to `us-east-1`).
- Configure a CodeBuild service role with the permissions required to authenticate to ECR, push images, write logs and access pipeline artifacts. Configure appropriate CodePipeline and ECS task execution roles.
- Build and push initial frontend and backend images before creating the ECS services. This can be done by running the build project once with the GitHub source, or by manually building and pushing the bootstrap images.
- Create an ECS cluster and two task definitions and services. Choose an appropriate ECS capacity option, task CPU/memory, and networking for your lab.

### 2. Configure ECS and the ALB

| Setting | Frontend service | Backend service |
| --- | --- | --- |
| Container name in task definition | `Frontendapp` | `Backendapp` |
| Container port | `80` | `3001` |
| Health endpoint | `/health` | `/health` |
| Connectivity | Public ALB target group | Private service discovery |
| Environment variable | `BACKEND_URL=http://backend:3001` | Not required by the current API |

The container names must match the names used in the generated image definition files (including capitalisation). Configure ECS Service Connect or Cloud Map so `backend` resolves correctly from the frontend task; adjust `BACKEND_URL` if the private DNS name differs.

Allow the ALB to reach the frontend on port 80. Restrict backend port 3001 to the required private application traffic. Do not expose the backend directly to the internet. Configure the ALB listener, target group and health checks for the chosen networking and ECS launch configuration.

### 3. Configure CodeBuild

The [buildspec file](buildspec.yml) uses the entire GitHub repository as its source and switches to the application subdirectory. Set the CodeBuild buildspec path to:

```text
Aws-Repo/CapstoneProject/react-node-ecs-v2/buildspec.yml
```

Use a Docker-capable build environment and enable privileged mode if needed to run Docker builds. Review the region and ECR repository variables before executing the build.

| Phase | Behaviour |
| --- | --- |
| `pre_build` | Retrieves the AWS account ID dynamically, determines the short Git commit hash, builds the ECR URI and authenticates Docker to ECR. |
| `build` | Builds separate backend and frontend images; also creates component-specific latest tags. |
| `post_build` | Pushes both versioned and latest tags to ECR, then generates the ECS image definition files. |

The image tags follow this convention:

```text
backend-<commit-hash>     frontend-<commit-hash>
backend-latest            frontend-latest
```

The two versioned images are referenced by separate deployment artifacts:

| Generated file | ECS container name |
| --- | --- |
| `imagedefinitions-frontend.json` | `Frontendapp` |
| `imagedefinitions-backend.json` | `Backendapp` |

Using the Git commit hash makes deployments easier to trace. These files are generated at build time and are included in the CodeBuild output artifact; they are not static files committed to the repository.

### 4. Configure CodePipeline

| Stage | Configuration |
| --- | --- |
| Source | Connect the GitHub repository and select the `main` branch. Enable automatic execution on source changes. |
| Build | Run the CodeBuild project and pass the source artifact from the Source stage. |
| Deploy | Configure two Amazon ECS standard deployment actions, targeting the frontend and backend services respectively. Use the Build output artifact as input and specify the corresponding image definition filename for each action. |

Each deployment action uses the image URI mapped to the container name in its definition file. The ECS services are then updated to use the newly built images.

## Deployment validation

This capstone exercise was used to validate the following workflow:

1. Run the initial pipeline and confirm that the Source, Build and Deploy stages succeed.
2. Check both container images in Amazon ECR and verify that the ECS services are running.
3. Open the public ALB URL and verify that the frontend can retrieve the current UTC time from the backend API.
4. Change the application from v1 to v2 and push the update to GitHub.
5. Confirm that the pipeline starts automatically, builds new images and updates the ECS services.
6. Refresh the application through the ALB and verify that the new version is displayed.

**Reported project outcome:** successful end-to-end execution of the CI/CD pipeline, automated deployment from v1 to v2, and application access through the ALB. The repository history records a frontend version 2 update. AWS console screenshots can be added here to document the pipeline execution, image tags, ECS deployments and before/after application views.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Local frontend cannot reach the API | Check the backend container status, `BACKEND_URL` and `docker compose logs`. |
| CodeBuild cannot find the buildspec | Verify the source is the repository root and the configured buildspec path. |
| Docker build or push fails | Check the build environment, ECR repository, AWS region, IAM permissions and ECR authentication. |
| ECS deploy action fails | Check the artifact filename, container name, ECS service and task definition, and task execution role. |
| ALB returns an error or target is unhealthy | Verify frontend task status, listener/target group configuration, `/health` and security groups. |
| Frontend loads but the API fails | Verify private backend DNS resolution, port 3001, `BACKEND_URL` and backend health. |

## Security and cost considerations

This is a training project, not a production-ready reference architecture. Keep credentials and secrets out of the repository, apply least-privilege IAM policies, restrict security group access and use dedicated lab resources. For a production deployment, consider HTTPS, secrets management, monitoring, image scanning, automated tests and rollback procedures.

AWS services may incur charges. After testing, remove **only the resources created for this lab**: stop/delete the ECS services, remove the ALB and target groups, delete the pipeline and build project, and clean up dedicated ECR images, log groups, artifacts and networking resources. Check AWS Billing for remaining charges. Review dependencies before deleting anything in a shared account.

## What I learned

- Connecting GitHub, CodePipeline, CodeBuild, ECR and ECS into a complete delivery workflow.
- Automating container builds and versioned application deployments.
- Separating public frontend traffic from private backend communication.
- Using health checks, build logs and application validation to troubleshoot a deployment.
- Applying DevOps practices to cloud infrastructure and application delivery.

## References

- [AWS CodeBuild buildspec reference](https://docs.aws.amazon.com/codebuild/latest/userguide/build-spec-ref.html)
- [Amazon ECS standard deploy action](https://docs.aws.amazon.com/codepipeline/latest/userguide/action-reference-ECS.html)
- [AWS CodePipeline image definition files](https://docs.aws.amazon.com/codepipeline/latest/userguide/file-reference.html)

## Author

**Djodi Sankaran** — Senior IT Infrastructure Engineer | Citrix, AWS Cloud & DevOps

[LinkedIn](https://www.linkedin.com/in/djodi-sankaran) · [GitHub](https://github.com/DJDevopsfr)

Security groups should permit ALB -> frontend:80 and the required frontend/task networking -> backend:3001 only.

The official nginx image automatically substitutes environment variables in `/etc/nginx/templates/*.template` when the container starts, so **the same frontend image can be deployed to dev/test/prod without rebuilding it**.
