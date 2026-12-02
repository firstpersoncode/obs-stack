# Repository Engineering Instructions

## 1. Purpose

This file defines repository level engineering instructions for AI coding agents and human contributors.

It describes how to inspect, understand, modify, test, and document this codebase.

The Hermes multi-agent operating model is defined separately in `.hermes.md`.

## 2. Read Project Context Before Working

Before performing repository engineering work:

1. Read this file.
2. Read applicable nested `AGENTS.md` files for the directories involved.
3. Consult the relevant Notion project documentation.
4. Inspect the actual repository structure and implementation.
5. Inspect the current Git state and relevant changes.
6. Identify existing conventions, dependencies, and constraints.
7. Confirm the task scope and acceptance criteria.

Do not assume that repository structure, commands, dependencies, or architectural decisions are known without inspecting the project.

## 3. Project Knowledge and Documentation

Notion is the authoritative source for project requirements, specifications, architecture, engineering decisions, and project state.

Before implementation:

- Locate the relevant project documentation.
- Read applicable requirements and technical specifications.
- Identify approved decisions and constraints.
- Check for unresolved decisions and known limitations.

When implementation changes an established project fact, update the relevant Notion documentation.

Do not duplicate the complete project knowledge base in this file.

This file should contain stable repository engineering instructions, not a second copy of project specifications.

## 4. Repository Inspection

Before changing code:

- Inspect the relevant directories and files.
- Identify application entry points.
- Understand relevant modules and dependencies.
- Trace existing behavior before modifying it.
- Inspect related tests.
- Check existing configuration and environment requirements.
- Review relevant Git changes.
- Identify generated files and files that should not be edited manually.

Prefer understanding the existing design over introducing a replacement architecture.

Do not assume that a file, module, endpoint, database table, or integration exists until verified.

## 5. Engineering Principles

### 5.1 Existing Conventions

Follow established conventions in the repository.

Do not introduce new frameworks, libraries, architectural patterns, or abstractions without a clear requirement and justification.

When an established convention is demonstrably problematic, explain the issue and propose a change rather than silently creating a competing convention.

### 5.2 Maintainability

Prefer:

- Clear boundaries and responsibilities.
- Small, cohesive modules.
- Explicit interfaces and contracts.
- Consistent naming.
- Predictable error handling.
- Appropriate validation.
- Readable and testable code.
- Minimal unnecessary dependencies.

Avoid:

- Unnecessary abstraction.
- Duplicate implementations.
- Hidden side effects.
- Unrelated refactoring.
- Hardcoded secrets or environment specific values.
- Dead code and unused dependencies.
- Silent error suppression.

### 5.3 Security

Treat security as an engineering requirement.

- Never commit credentials, tokens, private keys, or secrets.
- Do not expose sensitive values in logs or error messages.
- Validate untrusted input at appropriate boundaries.
- Apply authentication and authorization where required.
- Follow least privilege.
- Use secure defaults.
- Consider data exposure, injection, access control, and dependency risks.
- Do not weaken existing security controls to make tests pass.

### 5.4 Performance

Avoid unnecessary performance complexity.

Consider:

- Query efficiency.
- Network requests.
- Resource consumption.
- Caching correctness.
- Concurrency and synchronization.
- Memory usage.
- Rendering and interaction performance.
- Expected workload and scaling requirements.

Measure or inspect evidence before claiming a performance improvement.

## 6. Implementation Workflow

For each assigned engineering task:

1. Read the task and its acceptance criteria.
2. Read the relevant Notion specifications.
3. Inspect the existing implementation.
4. Identify the smallest coherent change that satisfies the requirement.
5. Identify affected interfaces, modules, and dependencies.
6. Implement the change following repository conventions.
7. Add or update relevant tests.
8. Run applicable validation.
9. Inspect the final diff.
10. Report the result and evidence.
11. Update relevant Notion documentation when project knowledge has changed.

Do not expand task scope without justification and authorization.

If the implementation reveals a conflict with an approved requirement or architecture decision, stop the affected work and raise the conflict before proceeding with a materially different approach.

## 7. Testing and Verification

Tests must provide evidence that the implementation satisfies its intended behavior.

Use the testing tools and commands established by the repository.

Before running tests:

- Inspect the project scripts and test configuration.
- Identify the relevant test scope.
- Understand any required services or environment variables.

When appropriate, validate:

- Unit behavior.
- Integration behavior.
- API contracts.
- Data validation.
- Error handling.
- Authorization boundaries.
- Regression scenarios.
- Build and static analysis results.

Do not claim tests passed unless they were actually executed and passed.

If tests cannot be executed, state why and identify what remains unverified.

Do not modify or remove tests merely to make an implementation appear successful.

## 8. Git and Change Management

Before modifying files:

- Inspect the current branch.
- Inspect the working tree.
- Preserve unrelated user changes.
- Understand existing uncommitted modifications.

When making changes:

- Keep changes focused on the assigned scope.
- Avoid overwriting unrelated work.
- Do not discard changes you did not create.
- Do not rewrite Git history or force push unless explicitly authorized.
- Do not commit or push unless the task or user authorizes it.

Before reporting completion:

- Review the complete diff.
- Check for accidental files or generated artifacts.
- Check for secrets and sensitive data.
- Confirm that the changes correspond to the requested scope.

## 9. Repository Commands and Environment

Do not invent development commands.

Discover the correct commands from the repository itself, including:

- `README` and contributor documentation.
- Package manager manifests and lockfiles.
- Build configuration.
- Test configuration.
- CI/CD workflows.
- Container and infrastructure definitions.
- Existing development scripts.

Use the package manager and runtime already established by the repository.

Do not change dependency managers or lockfiles without a justified requirement.

Do not assume that a local environment has every required service or secret configured.

## 10. Infrastructure and Configuration

Treat infrastructure, deployment, and environment configuration as production relevant code.

Before changing them:

- Inspect existing deployment architecture.
- Read relevant Notion architecture documentation.
- Understand environment boundaries.
- Identify secrets and permissions.
- Assess impact on existing deployments.
- Validate configuration using available tooling.

Do not introduce infrastructure changes outside the assigned scope.

Do not expose credentials or copy production secrets into local configuration.

## 11. Completion Report

Every completed engineering task should report:

- Summary of changes.
- Important files or components changed.
- Relevant design or implementation decisions.
- Tests and validation actually performed.
- Test results.
- Known limitations or remaining risks.
- Documentation updates.
- Git references where applicable.

Distinguish completed work from proposed follow-up work.

A task is not complete merely because code changes have been made. Completion must be supported by the task's acceptance criteria and verification evidence.

## 12. When Information Is Missing

When repository or project information is missing:

1. Search the repository and relevant Notion documentation.
2. Inspect existing implementation and configuration.
3. Identify what is known and what remains unknown.
4. Ask for clarification when a missing decision materially affects correctness, security, or scope.
5. Do not invent project conventions, commands, architecture, or requirements.

The objective is to make changes that are consistent with the actual project, not an assumed version of it.