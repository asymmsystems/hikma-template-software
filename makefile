# Makefile for project automation
PROJECT_NAME ?= {{concern}}
EMACS ?= emacs
ORG_FILES := $(wildcard *.org */*.org)
JBAKE_JAR := jbake.jar  # Downloaded on-demand
DOCKER_IMAGE := emacs-mu4e  # Custom image for mu4e
SUBDIRS := architecture adr bugs emails meetings notes rcas tasks  # For auto-includes

# Auto-detect GitHub repository from git remote
GIT_REMOTE_URL := $(shell git config --get remote.origin.url 2>/dev/null)
GITHUB_REPO := $(shell echo "$(GIT_REMOTE_URL)" | sed -E 's#.*github\.com[:/]([^/]+/[^.]+)(\.git)?$$#\1#')

# GitHub Pages deployment directory (can be overridden with: make deploy-site GH_PAGES_DIR=/custom/path)
GH_PAGES_DIR ?= site/output

# Init: Create directories, basic files, and JBake setup
init:
	mkdir -p $(SUBDIRS) code resources site/assets site/content site/templates site/output
	touch $(addsuffix .org,$(SUBDIRS)) emails.org $(PROJECT_NAME).org site/jbake.properties
	echo "site.title=$(PROJECT_NAME)" > site/jbake.properties  # Basic JBake config
	echo "<html><body><h1>{{title}}</h1>{{{content}}}</body></html>" > site/templates/index.ftl  # Simple template
	git submodule init  # For code/
	@echo "Initialized. Customize site/templates as needed."

# 1. Auto-update #+include in consolidations (e.g., for tasks.org, add lines for tasks/*.org)
update-includes:
	@for dir in $(SUBDIRS); do \
		consol=$$dir.org; \
		echo "* All $$dir" > $$consol.tmp; \
		for file in $$dir/*.org; do \
			echo "#+include: \"$$file\" :only-contents t" >> $$consol.tmp; \
		done; \
		mv $$consol.tmp $$consol; \
	done
	@echo "Consolidation files updated with #+include lines."

# 2. Build JBake site: Export Org to MD, then build
build-site: export-org-to-md
	@if [ ! -f $(JBAKE_JAR) ]; then curl -O https://jbake.org/files/jbake-2.6.7-bin.zip && unzip jbake-2.6.7-bin.zip && mv jbake-2.6.7-bin/jbake.jar . && rm -rf jbake-2.6.7-bin*; fi
	java -jar $(JBAKE_JAR) -b site  # Bake from site/ to site/output
	@echo "Site built in site/output. Serve with 'make serve-site'."

export-org-to-md:
	$(EMACS) --batch --eval "(require 'org)" $(PROJECT_NAME).org -f org-md-export-to-markdown  # Export dashboard to site/content/index.md
	@for file in $(addsuffix .org,$(SUBDIRS)); do \
		$(EMACS) --batch --eval "(require 'org)" $$file -f org-md-export-to-markdown; \
		mv $${file%.org}.md site/content/; \
	done
	@echo "Org files exported to Markdown in site/content."

serve-site:
	cd site/output && python3 -m http.server 8000  # Simple local server

# 3. Sync bugs with GitHub issues (creates individual bug files in bugs/* directory)
sync-bugs:
	@if [ -z "$(GITHUB_REPO)" ]; then \
		echo "Error: No GitHub remote detected."; \
		echo "  Either: git remote add origin https://github.com/owner/repo.git"; \
		echo "  Or run: make sync-bugs GITHUB_REPO=owner/repo"; \
		exit 1; \
	fi
	@command -v gh >/dev/null 2>&1 || { echo "Error: GitHub CLI (gh) required. Run 'make install-deps'"; exit 1; }
	@command -v jq >/dev/null 2>&1 || { echo "Error: jq required. Run 'make install-deps'"; exit 1; }
	@echo "Syncing issues from: $(GITHUB_REPO)"
	@mkdir -p bugs/
	@gh issue list --repo $(GITHUB_REPO) --state all --json number,title,body,state,labels,createdAt --limit 100 | \
	jq -c '.[]' | while read -r issue; do \
		num=$$(echo "$$issue" | jq -r '.number'); \
		title=$$(echo "$$issue" | jq -r '.title' | sed 's/"/\\"/g'); \
		body=$$(echo "$$issue" | jq -r '.body // ""' | sed 's/"/\\"/g'); \
		state=$$(echo "$$issue" | jq -r '.state'); \
		created=$$(echo "$$issue" | jq -r '.createdAt'); \
		labels=$$(echo "$$issue" | jq -r '.labels[].name' | tr '\n' ':' | sed 's/ /_/g;s/^/:/;s/:$$//'); \
		file="bugs/bug-$$num.org"; \
		{ \
			echo "#+title: Bug #$$num: $$title"; \
			echo "#+filetags: :bug$$labels:"; \
			echo "#+created: $$created"; \
			echo "#+state: $$state"; \
			echo ""; \
			echo "* Bug #$$num: $$title"; \
			echo ":PROPERTIES:"; \
			echo ":GITHUB_ISSUE: $$num"; \
			echo ":STATE: $$state"; \
			echo ":END:"; \
			echo ""; \
			echo "** Description"; \
			echo "$$body"; \
		} > "$$file"; \
		echo "  Created: $$file"; \
	done
	@echo "✓ Issues synced to bugs/* directory"
	@echo "Note: Run 'make update-includes' to update bugs.org references"

# 4. Manage Git submodules in code/
submodules-init:
	git submodule update --init --recursive code/
	@echo "Submodules initialized."

submodules-sync:
	git submodule foreach git pull origin main  # Or your branch
	@echo "Submodules synced."

# 5. Run mu4e in Docker for email sync (build image if needed)
build-mu4e-docker:
	docker build -t $(DOCKER_IMAGE) - <<EOF
	FROM alpine:latest
	RUN apk add --no-cache emacs git mu isync msmtp ca-certificates
	RUN emacs --batch --eval "(require 'package)" --eval "(add-to-list 'package-archives '(\"melpa\" . \"https://melpa.org/packages/\"))" --eval "(package-initialize)" --eval "(package-install 'mu4e)"
	EOF

sync-emails-docker: build-mu4e-docker
	docker run -v $(PWD)/emails:/emails -v ~/.mbsyncrc:/root/.mbsyncrc $(DOCKER_IMAGE) sh -c "mbsync -a && mu index --maildir=/emails && emacs --batch --eval '(require \"mu4e\")' --eval '(mu4e-update-index)'"
	@echo "Emails synced via Dockerized mu4e."

# 6. Additional brainstormed targets
export-pdf:
	$(EMACS) --batch --eval "(require 'org)" $(PROJECT_NAME).org -f org-latex-export-to-pdf
	@echo "Dashboard exported to PDF."

lint-org:
	@for file in $(ORG_FILES); do \
		$(EMACS) --batch --eval "(require 'org)" --eval "(find-file \"$$file\")" --eval "(unless (org-mode-p) (error \"Not Org file\"))" --eval "(org-lint)" || echo "Lint issues in $$file"; \
	done
	@echo "Org files linted."

generate-diagrams:
	$(EMACS) --batch $(ORG_FILES) -f org-babel-tangle  # Tangle PlantUML blocks
	java -jar plantuml.jar *.pu  # Assumes PlantUML JAR; generate PNGs
	@echo "Diagrams generated."

archive-completed:
	find tasks/ -name "*.org" -exec grep -q "DONE" {} \; -exec mv {} tasks/archive/ \;
	@echo "Completed tasks archived."

generate-report:
	$(EMACS) --batch --eval "(org-agenda nil \"t\")" --eval "(org-agenda-write \"todo-report.txt\")"
	@echo "TODO report generated."

backup-git:
	git add . && git commit -m "Auto-backup" && git push
	@echo "Project backed up to Git."

deploy-site:
	@if [ ! -d "site/output" ] || [ -z "$$(ls -A site/output 2>/dev/null)" ]; then \
		echo "Error: site/output is empty. Run 'make build-site' first."; \
		exit 1; \
	fi
	@if [ -z "$(GITHUB_REPO)" ]; then \
		echo "Error: No GitHub remote detected. Run: git remote add origin <url>"; \
		exit 1; \
	fi
	@echo "Deploying to gh-pages branch..."
	@rm -rf .tmp-gh-pages
	@git clone --depth 1 --branch gh-pages $(GIT_REMOTE_URL) .tmp-gh-pages || \
		(echo "gh-pages branch doesn't exist. Creating..." && \
		 git clone --depth 1 $(GIT_REMOTE_URL) .tmp-gh-pages && \
		 cd .tmp-gh-pages && \
		 git checkout --orphan gh-pages && \
		 git rm -rf . 2>/dev/null || true)
	@cp -r site/output/* .tmp-gh-pages/
	@cd .tmp-gh-pages && \
		git add . && \
		git commit -m "Deploy site: $$(date '+%Y-%m-%d %H:%M:%S')" && \
		git push origin gh-pages
	@rm -rf .tmp-gh-pages
	@echo "✓ Site deployed to gh-pages branch"
	@echo "  Enable in repo Settings → Pages → Source: gh-pages branch"

ai-suggest:
	curl -s -X POST http://localhost:11434/api/generate -d '{"model": "llama3", "prompt": "Suggest content for $(TYPE) in project $(PROJECT_NAME)"}' > new-$(TYPE).org  # Local Ollama AI

run-tests:
	@for repo in code/*; do \
		cd $$repo && pytest || echo "Tests failed in $$repo"; \
	done
	@echo "Code tests run."

# All: Common workflow
all: init update-includes submodules-sync sync-emails-docker sync-bugs build-site

.PHONY: init update-includes build-site export-org-to-md serve-site sync-bugs submodules-init submodules-sync build-mu4e-docker sync-emails-docker export-pdf lint-org generate-diagrams archive-completed generate-report backup-git deploy-site ai-suggest run-tests all


# Watch: Auto-run on changes (uses inotifywait on Linux, fswatch on macOS)
# Install: Linux - sudo apt install inotify-tools; macOS - brew install fswatch
watch:
	@if [ "$(shell uname)" = "Linux" ]; then \
		if ! command -v inotifywait >/dev/null; then echo "Install inotify-tools"; exit 1; fi; \
		while true; do inotifywait -e modify $(ORG_FILES); make roam-rebuild agenda-export; done; \
	elif [ "$(shell uname)" = "Darwin" ]; then \
		if ! command -v fswatch >/dev/null; then echo "Install fswatch (brew install fswatch)"; exit 1; fi; \
		while true; do fswatch -1 $(ORG_FILES); make roam-rebuild agenda-export; done; \
	else \
		echo "Unsupported OS for watch: $(shell uname)"; exit 1; \
	fi


# Makefile for project automation
# Required Tools:
# - Emacs: Core for Org processing (install: sudo apt install emacs / brew install emacs)
# - inotify-tools (Linux for watch): sudo apt install inotify-tools
# - fswatch (macOS for watch): brew install fswatch
# - Java & PlantUML JAR (for diagrams): Download from plantuml.com
# - curl (for AI/api calls): Usually pre-installed
# Run 'make check-deps' to verify; 'make install-deps' to attempt auto-install (OS-specific)

PROJECT_NAME ?= {{concern}}
EMACS ?= emacs
ORG_FILES := $(wildcard *.org */*.org)

# Dependency lists (expand as needed)
COMMON_DEPS := emacs curl jq gh
LINUX_DEPS := inotify-tools
MAC_DEPS := fswatch

check-deps:
	@for dep in $(COMMON_DEPS); do command -v $$dep >/dev/null || echo "Missing: $$dep"; done
	@if [ "$(shell uname)" = "Linux" ]; then for dep in $(LINUX_DEPS); do command -v $$dep >/dev/null || echo "Missing (Linux): $$dep"; done; fi
	@if [ "$(shell uname)" = "Darwin" ]; then for dep in $(MAC_DEPS); do command -v $$dep >/dev/null || echo "Missing (macOS): $$dep"; done; fi
	@echo "Dependency check complete. Install missing ones manually if needed."

install-deps:
	@if [ "$(shell uname)" = "Linux" ]; then sudo apt update && sudo apt install -y $(COMMON_DEPS) $(LINUX_DEPS); \
	elif [ "$(shell uname)" = "Darwin" ]; then brew install $(COMMON_DEPS) $(MAC_DEPS); \
	else echo "Unsupported OS for auto-install"; exit 1; fi
	@echo "Dependencies installed (PlantUML/Java manual)."

init: install-deps check-deps
	mkdir -p architecture adr bugs code emails meetings notes rcas resources tasks site/assets site/content site/templates site/output scripts .templates
	# ... (rest of init as before)

# Add validation target
validate:
	@echo "Validating project structure..."
	@test -f $(PROJECT_NAME).org || (echo "ERROR: Dashboard missing" && exit 1)
	@test -d architecture || (echo "ERROR: architecture/ missing" && exit 1)
	# Add more checks

# Add pre-commit hook installation
hooks:
	echo "make validate" > .git/hooks/pre-commit
	chmod +x .git/hooks/pre-commit

# Current sync-code is too aggressive
sync-code:
	@for repo in code/*/; do \
		if [ -d "$$repo/.git" ]; then \
			echo "Updating $$repo..."; \
			(cd "$$repo" && git fetch --all && git status); \
		fi; \
	done

# Enhanced backup with rotation
backup:
	@backup_name="$(PROJECT_NAME)-$(shell date +%Y%m%d-%H%M%S).tar.gz"
	@tar -czf backups/$$backup_name --exclude=code --exclude=backups .
	@find backups -name "$(PROJECT_NAME)-*.tar.gz" -mtime +30 -delete
	@echo "Backup created: $$backup_name"

metrics:
	@echo "Collecting project metrics..."
	@echo "Tasks: $$(grep -c "^\* TODO" tasks/*.org)"
	@echo "Completed: $$(grep -c "^\* DONE" tasks/*.org)"
	@echo "ADRs: $$(ls adr/*.org 2>/dev/null | wc -l)"







# ============================================================================
# Architecture Project Management Makefile
# ============================================================================
# A comprehensive automation system for architecture project management
# Usage: make help
# ============================================================================

# Configuration Variables
# ============================================================================
PROJECT_NAME ?= my-project
AUTHOR_NAME ?= $(shell git config user.name || echo "Your Name")
SHELL := /bin/bash
EMACS ?= emacs
DATE := $(shell date +%Y%m%d)
DATETIME := $(shell date +%Y%m%d-%H%M%S)

# Directory Variables
# ============================================================================
DIRS := architecture adr backups changes code dependencies diagrams \
        docs emails meetings metrics notes rcas resources reviews \
        risks scripts stakeholders tasks technical-debt
DIAGRAM_SRC := diagrams/src
DIAGRAM_GEN := diagrams/generated
SCRIPTS_DIR := scripts

# File Collections
# ============================================================================
ORG_FILES := $(wildcard *.org */*.org)
INDEX_FILES := architecture.org adrs.org changes.org dependencies.org \
               emails.org meetings.org metrics.org notes.org rcas.org \
               reviews.org risks.org stakeholders.org tasks.org \
               technical-debt.org
TASK_FILES := $(wildcard tasks/*.org)
ADR_FILES := $(wildcard adr/*.org)

# Tool Detection
# ============================================================================
HAS_PLANTUML := $(shell command -v plantuml 2> /dev/null)
HAS_PANDOC := $(shell command -v pandoc 2> /dev/null)
HAS_INOTIFY := $(shell command -v inotifywait 2> /dev/null)

# Colors for Output
# ============================================================================
RED := \033[0;31m
GREEN := \033[0;32m
YELLOW := \033[1;33m
BLUE := \033[0;34m
NC := \033[0m # No Color

# Default Target
# ============================================================================
.DEFAULT_GOAL := help

# Phony Targets
# ============================================================================
.PHONY: all help init validate clean backup metrics status \
        index agenda roam-rebuild tangle diagrams watch \
        sync-code sync-emails report weekly monthly \
        setup-hooks check-tools new ai-assist \
        archive-project test lint

# Help System
# ============================================================================
help:
	@echo -e "$(BLUE)Architecture Project Management System$(NC)"
	@echo -e "$(BLUE)=======================================$(NC)"
	@echo ""
	@echo -e "$(YELLOW)Project Setup:$(NC)"
	@echo "  make init          - Initialize new project structure"
	@echo "  make validate      - Validate project structure"
	@echo "  make setup-hooks   - Install git hooks"
	@echo ""
	@echo -e "$(YELLOW)Content Creation:$(NC)"
	@echo "  make new TYPE=task TITLE=\"My Task\" - Create new item"
	@echo "    Types: task, meeting, adr, rca, risk, change, review, note"
	@echo ""
	@echo -e "$(YELLOW)Project Management:$(NC)"
	@echo "  make status        - Show project status"
	@echo "  make metrics       - Generate metrics report"
	@echo "  make agenda        - Export agenda view"
	@echo "  make weekly        - Generate weekly report"
	@echo "  make monthly       - Generate monthly report"
	@echo ""
	@echo -e "$(YELLOW)Synchronization:$(NC)"
	@echo "  make sync-code     - Update all code repositories"
	@echo "  make sync-emails   - Sync emails (requires mu4e)"
	@echo "  make index         - Rebuild project index"
	@echo "  make roam-rebuild  - Rebuild org-roam database"
	@echo ""
	@echo -e "$(YELLOW)Documentation:$(NC)"
	@echo "  make diagrams      - Generate all diagrams"
	@echo "  make report        - Generate full project report"
	@echo "  make tangle        - Extract code from org files"
	@echo ""
	@echo -e "$(YELLOW)Maintenance:$(NC)"
	@echo "  make backup        - Create project backup"
	@echo "  make clean         - Clean generated files"
	@echo "  make validate      - Check project health"
	@echo "  make archive-project - Archive completed project"
	@echo ""
	@echo -e "$(YELLOW)Development:$(NC)"
	@echo "  make watch         - Watch for changes"
	@echo "  make test          - Run tests"
	@echo "  make lint          - Lint org files"
	@echo ""
	@echo -e "$(GREEN)Current Project: $(PROJECT_NAME)$(NC)"

# Project Initialization
# ============================================================================
init: check-tools
	@echo -e "$(YELLOW)Initializing project: $(PROJECT_NAME)$(NC)"
	@# Create directory structure
	@mkdir -p $(DIRS)
	@mkdir -p $(DIAGRAM_SRC) $(DIAGRAM_GEN)
	@mkdir -p scripts/{setup,maintenance}
	@mkdir -p docs/{api,guides,specifications}
	@mkdir -p metrics/{performance,kpis,reports}
	@mkdir -p stakeholders/profiles
	@mkdir -p backups
	
	@# Create .gitkeep files
	@find . -type d -empty -exec touch {}/.gitkeep \;
	
	@# Create index files
	@for file in $(INDEX_FILES); do \
		if [ ! -f $$file ]; then \
			echo "#+title: $${file%.org} Overview" > $$file; \
			echo "#+filetags: :index:" >> $$file; \
			echo "#+created: $(shell date +'%Y-%m-%d %H:%M:%S')" >> $$file; \
			echo "" >> $$file; \
			echo ":PROPERTIES:" >> $$file; \
			echo ":ID: $(shell uuidgen)" >> $$file; \
			echo ":END:" >> $$file; \
		fi; \
	done
	
	@# Create dashboard
	@if [ ! -f $(PROJECT_NAME).org ]; then \
		sed -e 's/{{project-name}}/$(PROJECT_NAME)/g' \
		    -e 's/{{author-name}}/$(AUTHOR_NAME)/g' \
		    -e 's/{{status}}/active/g' \
		    templates/dashboard.org > $(PROJECT_NAME).org 2>/dev/null || \
		echo "#+title: Project: $(PROJECT_NAME)" > $(PROJECT_NAME).org; \
	fi
	
	@# Create README
	@echo "# $(PROJECT_NAME)" > README.org
	@echo "" >> README.org
	@echo "Architecture project managed with org-mode." >> README.org
	
	@# Create .gitignore
	@echo "backups/" > .gitignore
	@echo ".index" >> .gitignore
	@echo ".todos" >> .gitignore
	@echo "*.tmp" >> .gitignore
	@echo "diagrams/generated/" >> .gitignore
	@echo "*~" >> .gitignore
	@echo ".#*" >> .gitignore
	@echo "\\#*#" >> .gitignore
	
	@# Initialize git if needed
	@if [ ! -d .git ]; then \
		git init; \
		git add .; \
		git commit -m "Initial project structure"; \
	fi
	
	@echo -e "$(GREEN)✓ Project initialized successfully!$(NC)"
	@make validate

# Project Validation
# ============================================================================
validate:
	@echo -e "$(YELLOW)Validating project structure...$(NC)"
	@ERRORS=0; \
	for dir in $(DIRS); do \
		if [ ! -d $$dir ]; then \
			echo -e "$(RED)✗ Missing directory: $$dir$(NC)"; \
			ERRORS=$$((ERRORS + 1)); \
		fi; \
	done; \
	for file in $(INDEX_FILES) $(PROJECT_NAME).org; do \
		if [ ! -f $$file ]; then \
			echo -e "$(RED)✗ Missing file: $$file$(NC)"; \
			ERRORS=$$((ERRORS + 1)); \
		fi; \
	done; \
	if [ $$ERRORS -eq 0 ]; then \
		echo -e "$(GREEN)✓ Project structure valid$(NC)"; \
	else \
		echo -e "$(RED)✗ Found $$ERRORS issues$(NC)"; \
		exit 1; \
	fi

# Tool Checking
# ============================================================================
check-tools:
	@echo -e "$(YELLOW)Checking required tools...$(NC)"
	@command -v git >/dev/null 2>&1 || { echo -e "$(RED)git is required$(NC)"; exit 1; }
	@command -v $(EMACS) >/dev/null 2>&1 || { echo -e "$(RED)emacs is required$(NC)"; exit 1; }
	@echo -e "$(GREEN)✓ Core tools available$(NC)"
	@# Check optional tools
	@command -v plantuml >/dev/null 2>&1 || echo -e "$(YELLOW)! plantuml not found (diagram generation disabled)$(NC)"
	@command -v pandoc >/dev/null 2>&1 || echo -e "$(YELLOW)! pandoc not found (report generation limited)$(NC)"
	@command -v inotifywait >/dev/null 2>&1 || echo -e "$(YELLOW)! inotify-tools not found (watch disabled)$(NC)"

# Content Creation
# ============================================================================
new:
	@if [ -z "$(TYPE)" ] || [ -z "$(TITLE)" ]; then \
		echo -e "$(RED)Usage: make new TYPE=<type> TITLE=\"<title>\"$(NC)"; \
		echo "Types: task, meeting, adr, rca, risk, change, review, note, email"; \
		exit 1; \
	fi
	@# Generate filename
	@FILENAME="$(TYPE)-$(DATE)-$$(echo '$(TITLE)' | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9]/-/g' | sed 's/--*/-/g').org"; \
	@FILEPATH=""; \
	@case $(TYPE) in \
		task) FILEPATH="tasks/$$FILENAME" ;; \
		meeting) FILEPATH="meetings/$$FILENAME" ;; \
		adr) \
			COUNT=$$(ls adr/adr-*.org 2>/dev/null | wc -l); \
			NUMBER=$$(printf "%03d" $$((COUNT + 1))); \
			FILENAME="adr-$$NUMBER-$$(echo '$(TITLE)' | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9]/-/g').org"; \
			FILEPATH="adr/$$FILENAME" ;; \
		rca) FILEPATH="rcas/$$FILENAME" ;; \
		risk) FILEPATH="risks/$$FILENAME" ;; \
		change) FILEPATH="changes/$$FILENAME" ;; \
		review) FILEPATH="reviews/$$FILENAME" ;; \
		note) FILEPATH="notes/$$FILENAME" ;; \
		email) FILEPATH="emails/$$FILENAME" ;; \
		*) echo -e "$(RED)Unknown type: $(TYPE)$(NC)"; exit 1 ;; \
	esac; \
	@# Create file from template
	@if [ -f "$${FILEPATH%/*}/template.org" ]; then \
		cp "$${FILEPATH%/*}/template.org" "$$FILEPATH"; \
		sed -i "s/%^{Title}/$(TITLE)/g" "$$FILEPATH"; \
		sed -i "s/{{number}}/$$NUMBER/g" "$$FILEPATH" 2>/dev/null || true; \
		echo -e "$(GREEN)✓ Created: $$FILEPATH$(NC)"; \
		echo -e "$(YELLOW)  Edit the file to complete the template placeholders$(NC)"; \
	else \
		echo -e "$(RED)✗ Template not found for type: $(TYPE)$(NC)"; \
		exit 1; \
	fi

# Status and Metrics
# ============================================================================
status:
	@echo -e "$(BLUE)Project Status: $(PROJECT_NAME)$(NC)"
	@echo -e "$(BLUE)===================================$(NC)"
	@echo ""
	@echo -e "$(YELLOW)Tasks:$(NC)"
	@TOTAL_TASKS=$$(grep -h "^\* TODO" tasks/*.org 2>/dev/null | wc -l || echo 0); \
	DONE_TASKS=$$(grep -h "^\* DONE" tasks/*.org 2>/dev/null | wc -l || echo 0); \
	IN_PROGRESS=$$(grep -h "^\* IN-PROGRESS" tasks/*.org 2>/dev/null | wc -l || echo 0); \
	echo "  Total: $$TOTAL_TASKS | Done: $$DONE_TASKS | In Progress: $$IN_PROGRESS"
	@echo ""
	@echo -e "$(YELLOW)Architecture:$(NC)"
	@ADR_COUNT=$$(ls adr/adr-*.org 2>/dev/null | wc -l || echo 0); \
	ADR_PROPOSED=$$(grep -l ":STATUS:.*proposed" adr/*.org 2>/dev/null | wc -l || echo 0); \
	ADR_ACCEPTED=$$(grep -l ":STATUS:.*accepted" adr/*.org 2>/dev/null | wc -l || echo 0); \
	echo "  ADRs: $$ADR_COUNT (Proposed: $$ADR_PROPOSED, Accepted: $$ADR_ACCEPTED)"
	@echo ""
	@echo -e "$(YELLOW)Risks:$(NC)"
	@HIGH_RISKS=$$(grep -l ":RISK_SCORE:.*[7-9]" risks/*.org 2>/dev/null | wc -l || echo 0); \
	MED_RISKS=$$(grep -l ":RISK_SCORE:.*[4-6]" risks/*.org 2>/dev/null | wc -l || echo 0); \
	LOW_RISKS=$$(grep -l ":RISK_SCORE:.*[1-3]" risks/*.org 2>/dev/null | wc -l || echo 0); \
	echo "  High: $$HIGH_RISKS | Medium: $$MED_RISKS | Low: $$LOW_RISKS"
	@echo ""
	@echo -e "$(YELLOW)Recent Activity:$(NC)"
	@find . -name "*.org" -mtime -7 -type f | head -5 | sed 's/^/  /'

metrics:
	@echo -e "$(YELLOW)Generating metrics report...$(NC)"
	@mkdir -p metrics/reports
	@REPORT="metrics/reports/metrics-$(DATE).org"
	@echo "#+title: Metrics Report - $(DATE)" > $$REPORT
	@echo "#+date: $(shell date +'%Y-%m-%d %H:%M:%S')" >> $$REPORT
	@echo "" >> $$REPORT
	@echo "* Task Metrics" >> $$REPORT
	@echo "| Metric | Count |" >> $$REPORT
	@echo "|--------+-------|" >> $$REPORT
	@echo "| TODO | $$(grep -h "^\* TODO" tasks/*.org 2>/dev/null | wc -l || echo 0) |" >> $$REPORT
	@echo "| DONE | $$(grep -h "^\* DONE" tasks/*.org 2>/dev/null | wc -l || echo 0) |" >> $$REPORT
	@echo "| IN-PROGRESS | $$(grep -h "^\* IN-PROGRESS" tasks/*.org 2>/dev/null | wc -l || echo 0) |" >> $$REPORT
	@echo "" >> $$REPORT
	@echo "* Velocity" >> $$REPORT
	@echo "Tasks completed this week: $$(find tasks -name "*.org" -mtime -7 -exec grep -l "^\* DONE" {} \; | wc -l)" >> $$REPORT
	@echo "" >> $$REPORT
	@echo -e "$(GREEN)✓ Report saved to: $$REPORT$(NC)"

# Indexing and Search
# ============================================================================
index:
	@echo -e "$(YELLOW)Building project index...$(NC)"
	@echo "# Project Index - Generated $(shell date)" > .index
	@echo "" >> .index
	@find . -name "*.org" -type f | while read file; do \
		TITLE=$$(grep -m1 "^#+title:" "$$file" 2>/dev/null | cut -d: -f2- | sed 's/^ *//'); \
		if [ -n "$$TITLE" ]; then \
			echo "$$file :: $$TITLE" >> .index; \
		fi; \
	done
	@# Build TODO index
	@echo "# TODO Index - Generated $(shell date)" > .todos
	@grep -n "^\* TODO" $(ORG_FILES) 2>/dev/null >> .todos || true
	@echo -e "$(GREEN)✓ Index rebuilt$(NC)"

# Org-mode Integration
# ============================================================================
agenda:
	@echo -e "$(YELLOW)Generating agenda...$(NC)"
	@$(EMACS) --batch \
		--eval "(require 'org)" \
		--eval "(setq org-agenda-files '(\"tasks.org\" \"meetings.org\" \"rcas.org\"))" \
		--eval "(org-agenda nil \"a\")" \
		--eval "(org-agenda-write \"agenda-$(DATE).html\")" 2>/dev/null
	@echo -e "$(GREEN)✓ Agenda exported to: agenda-$(DATE).html$(NC)"

roam-rebuild:
	@echo -e "$(YELLOW)Rebuilding org-roam database...$(NC)"
	@$(EMACS) --batch \
		--eval "(require 'org-roam)" \
		--eval "(setq org-roam-directory \"$(shell pwd)\")" \
		--eval "(org-roam-db-sync)" 2>/dev/null || \
		echo -e "$(YELLOW)! org-roam not configured$(NC)"

tangle:
	@echo -e "$(YELLOW)Tangling code blocks...$(NC)"
	@$(EMACS) --batch \
		--eval "(require 'org)" \
		--eval "(setq org-confirm-babel-evaluate nil)" \
		$(ORG_FILES) \
		-f org-babel-tangle 2>/dev/null
	@echo -e "$(GREEN)✓ Code blocks tangled$(NC)"

# Synchronization
# ============================================================================
sync-code:
	@echo -e "$(YELLOW)Syncing code repositories...$(NC)"
	@if [ -d code ]; then \
		for repo in code/*/; do \
			if [ -d "$$repo/.git" ]; then \
				echo -e "$(BLUE)Updating $$repo$(NC)"; \
				(cd "$$repo" && \
				 git fetch --all && \
				 CHANGES=$$(git status --porcelain | wc -l); \
				 if [ $$CHANGES -gt 0 ]; then \
					echo -e "$(YELLOW)  ! $$CHANGES uncommitted changes$(NC)"; \
				 else \
					BEHIND=$$(git rev-list HEAD..@{u} --count 2>/dev/null || echo 0); \
					if [ $$BEHIND -gt 0 ]; then \
						echo -e "$(YELLOW)  $$BEHIND commits behind$(NC)"; \
					else \
						echo -e "$(GREEN)  ✓ Up to date$(NC)"; \
					fi; \
				 fi); \
			fi; \
		done; \
	else \
		echo -e "$(YELLOW)No code directory found$(NC)"; \
	fi

sync-emails:
	@echo -e "$(YELLOW)Syncing emails...$(NC)"
	@if command -v mu >/dev/null 2>&1; then \
		mu index --maildir=~/Maildir; \
		echo -e "$(GREEN)✓ Email index updated$(NC)"; \
	else \
		echo -e "$(YELLOW)! mu4e not installed$(NC)"; \
	fi

# Diagram Generation
# ============================================================================
diagrams:
ifdef HAS_PLANTUML
	@echo -e "$(YELLOW)Generating diagrams...$(NC)"
	@mkdir -p $(DIAGRAM_GEN)
	@for src in $(DIAGRAM_SRC)/*.puml; do \
		if [ -f "$$src" ]; then \
			BASE=$$(basename "$$src" .puml); \
			echo "  Processing $$BASE..."; \
			plantuml -tpng -o "../generated" "$$src"; \
		fi; \
	done
	@# Extract and process PlantUML from org files
	@$(EMACS) --batch \
		--eval "(require 'org)" \
		--eval "(setq org-plantuml-jar-path \"$(shell which plantuml)\")" \
		--eval "(setq org-confirm-babel-evaluate nil)" \
		architecture/*.org \
		-f org-babel-execute-buffer 2>/dev/null || true
	@echo -e "$(GREEN)✓ Diagrams generated$(NC)"
else
	@echo -e "$(YELLOW)! PlantUML not installed - skipping diagram generation$(NC)"
endif

# Reporting
# ============================================================================
report: validate metrics
	@echo -e "$(YELLOW)Generating project report...$(NC)"
	@REPORT="project-report-$(DATE).org"
	@echo "#+title: Project Report: $(PROJECT_NAME)" > $$REPORT
	@echo "#+date: $(shell date +'%Y-%m-%d')" >> $$REPORT
	@echo "#+options: toc:2 num:t" >> $$REPORT
	@echo "" >> $$REPORT
	@echo "* Executive Summary" >> $$REPORT
	@echo "" >> $$REPORT
	@echo "* Status Overview" >> $$REPORT
	@make status | tail -n +3 >> $$REPORT
	@echo "" >> $$REPORT
	@echo "* Architecture Decisions" >> $$REPORT
	@echo "#+INCLUDE: \"adrs.org\" :lines \"10-\"" >> $$REPORT
	@echo "" >> $$REPORT
	@echo "* Risk Analysis" >> $$REPORT
	@echo "#+INCLUDE: \"risks.org\" :lines \"10-\"" >> $$REPORT
	@echo "" >> $$REPORT
	@echo "* Technical Debt" >> $$REPORT
	@echo "#+INCLUDE: \"technical-debt.org\" :lines \"10-\"" >> $$REPORT
	@echo -e "$(GREEN)✓ Report saved to: $$REPORT$(NC)"
ifdef HAS_PANDOC
	@pandoc -f org -t html -o "$${REPORT%.org}.html" "$$REPORT"
	@echo -e "$(GREEN)✓ HTML version: $${REPORT%.org}.html$(NC)"
endif

weekly:
	@echo -e "$(YELLOW)Generating weekly report...$(NC)"
	@./scripts/maintenance/weekly-report.sh || echo "Weekly report script not found"

monthly:
	@echo -e "$(YELLOW)Generating monthly report...$(NC)"
	@./scripts/maintenance/monthly-report.sh || echo "Monthly report script not found"

# Backup and Archive
# ============================================================================
backup:
	@echo -e "$(YELLOW)Creating backup...$(NC)"
	@mkdir -p backups
	@BACKUP_NAME="$(PROJECT_NAME)-$(DATETIME).tar.gz"
	@tar -czf "backups/$$BACKUP_NAME" \
		--exclude=backups \
		--exclude=code \
		--exclude=.git \
		--exclude="*.tmp" \
		--exclude="*~" \
		.
	@echo -e "$(GREEN)✓ Backup created: backups/$$BACKUP_NAME$(NC)"
	@# Rotate old backups (keep last 10)
	@cd backups && ls -t *.tar.gz 2>/dev/null | tail -n +11 | xargs -r rm
	@# Git backup
	@if [ -d .git ]; then \
		git add -A && \
		git diff --cached --quiet || \
		git commit -m "Auto-backup: $(DATETIME)" && \
		echo -e "$(GREEN)✓ Changes committed to git$(NC)" || \
		echo -e "$(YELLOW)! No changes to commit$(NC)"; \
	fi

archive-project:
	@echo -e "$(YELLOW)Archiving project...$(NC)"
	@read -p "Are you sure you want to archive this project? [y/N] " -n 1 -r; \
	echo; \
	if [[ $$REPLY =~ ^[Yy]$$ ]]; then \
		make backup; \
		echo "ARCHIVED: $(shell date)" >> README.org; \
		git add -A && git commit -m "Project archived"; \
		echo -e "$(GREEN)✓ Project archived$(NC)"; \
	fi

# Development Tools
# ============================================================================
watch:
ifdef HAS_INOTIFY
	@echo -e "$(YELLOW)Watching for changes...$(NC)"
	@while true; do \
		inotifywait -qre modify,create,delete --exclude '\.git' . && \
		make index roam-rebuild; \
	done
else
	@echo -e "$(RED)inotify-tools not installed$(NC)"
	@exit 1
endif

lint:
	@echo -e "$(YELLOW)Linting org files...$(NC)"
	@ISSUES=0; \
	for file in $(ORG_FILES); do \
		if ! grep -q "^#+title:" "$$file"; then \
			echo -e "$(YELLOW)! $$file: missing title$(NC)"; \
			ISSUES=$$((ISSUES + 1)); \
		fi; \
		if ! grep -q ":ID:" "$$file"; then \
			echo -e "$(YELLOW)! $$file: missing ID property$(NC)"; \
			ISSUES=$$((ISSUES + 1)); \
		fi; \
	done; \
	if [ $$ISSUES -eq 0 ]; then \
		echo -e "$(GREEN)✓ No issues found$(NC)"; \
	else \
		echo -e "$(YELLOW)Found $$ISSUES issues$(NC)"; \
	fi

test:
	@echo -e "$(YELLOW)Running tests...$(NC)"
	@make validate
	@make lint
	@echo -e "$(GREEN)✓ All tests passed$(NC)"

# Git Hooks
# ============================================================================
setup-hooks:
	@echo -e "$(YELLOW)Setting up git hooks...$(NC)"
	@mkdir -p .git/hooks
	@echo "#!/bin/bash" > .git/hooks/pre-commit
	@echo "make validate" >> .git/hooks/pre-commit
	@echo "make lint" >> .git/hooks/pre-commit
	@chmod +x .git/hooks/pre-commit
	@echo -e "$(GREEN)✓ Git hooks installed$(NC)"

# Cleanup
# ============================================================================
clean:
	@echo -e "$(YELLOW)Cleaning generated files...$(NC)"
	@rm -f *~ \#*\# .\#*
	@rm -f agenda-*.html
	@rm -rf $(DIAGRAM_GEN)/*
	@rm -f project-report-*.org project-report-*.html
	@find . -name "*.tmp" -delete
	@echo -e "$(GREEN)✓ Cleaned$(NC)"

# AI Integration (Optional)
# ============================================================================
ai-assist:
	@echo -e "$(YELLOW)AI assistance not configured$(NC)"
	@echo "To enable:"
	@echo "1. Install an AI tool (ollama, openai-cli, etc.)"
	@echo "2. Create scripts/ai-assist.sh"
	@echo "3. Update this target"

# All Target
# ============================================================================
all: validate index roam-rebuild metrics diagrams report
	@echo -e "$(GREEN)✓ All tasks completed$(NC)"


# In governance.mk
adr-review:
	@echo "Creating ADR review branch..."
	@git checkout -b adr/$(ADR_NUMBER)-review
	@git add architecture/decisions/adr/$(ADR_NUMBER).org
	@git commit -m "docs(adr): Add $(ADR_NUMBER) for review"
	@git push -u origin adr/$(ADR_NUMBER)-review
	@gh pr create \
		--title "ADR $(ADR_NUMBER): $(TITLE)" \
		--body "$$(cat .hikma/templates/adr-pr-template.md)" \
		--label "adr,architecture" \
		--reviewer "$(REVIEWERS)"

# Review workflow steps
review-start:
	@REVIEW_ID=$$(date +%Y%m%d-%H%M%S); \
	cp .hikma/templates/review-template.org governance/reviews/review-$$REVIEW_ID.org
	@echo "Created review: governance/reviews/review-$$REVIEW_ID.org"

review-submit:
	@git add governance/reviews/
	@git commit -m "review: Add review feedback"
	@gh pr comment --body "Review feedback added in governance/reviews/"

# In governance.mk
adr-review:
	@echo "Creating ADR review branch..."
	@git checkout -b adr/$(ADR_NUMBER)-review
	@git add architecture/decisions/adr/$(ADR_NUMBER).org
	@git commit -m "docs(adr): Add $(ADR_NUMBER) for review"
	@git push -u origin adr/$(ADR_NUMBER)-review
	@gh pr create \
		--title "ADR $(ADR_NUMBER): $(TITLE)" \
		--body "$$(cat .hikma/templates/adr-pr-template.md)" \
		--label "adr,architecture" \
		--reviewer "$(REVIEWERS)"

# Review workflow steps
review-start:
	@REVIEW_ID=$$(date +%Y%m%d-%H%M%S); \
	cp .hikma/templates/review-template.org governance/reviews/review-$$REVIEW_ID.org
	@echo "Created review: governance/reviews/review-$$REVIEW_ID.org"

review-submit:
	@git add governance/reviews/
	@git commit -m "review: Add review feedback"
	@gh pr comment --body "Review feedback added in governance/reviews/"

# In base.mk
backup-project:
	@BACKUP_NAME="$(PROJECT_NAME)-$(shell date +%Y%m%d-%H%M%S).tar.gz"
	@echo "Creating project backup: $$BACKUP_NAME"
	@mkdir -p .hikma/backups
	@tar -czf .hikma/backups/$$BACKUP_NAME \
		--exclude='.git' \
		--exclude='.hikma/backups' \
		--exclude='.hikma/cache' \
		--exclude='codebase' \
		.
	@echo "Backup size: $$(du -h .hikma/backups/$$BACKUP_NAME | cut -f1)"
	@# Keep only last 5 backups
	@ls -t .hikma/backups/*.tar.gz | tail -n +6 | xargs -r rm
	
backup-to-s3:
	@$(MAKE) backup-project
	@LATEST_BACKUP=$$(ls -t .hikma/backups/*.tar.gz | head -1)
	@aws s3 cp $$LATEST_BACKUP s3://$(BACKUP_BUCKET)/projects/$(PROJECT_NAME)/

list-tasks:
	@PAGE=$(PAGE) PAGE_SIZE=$(PAGE_SIZE) \
		$(MAKE) run-script CATEGORY=utilities SCRIPT=pagination ARGS="tasks"

search-items:
	@FILTER="$(FILTER)" \
		$(MAKE) run-script CATEGORY=utilities SCRIPT=search-project

# Quick search across all files
search:
	@grep -i "$(TERM)" .index | cut -d: -f1 | xargs -I {} echo "[[file:{}]]"

# Find files by type
find-by-type:
	@awk -F: '/\[$(TYPE)\]/ {print $$1}' .index

# Generate index
index-rebuild:
	@echo "# Project Index - Generated $(shell date)" > .index
	@find . -name "*.org" -type f | while read -r file; do \
		TITLE=$$(grep -m1 "^#+title:" "$$file" 2>/dev/null | cut -d: -f2-); \
		TYPE=$$(grep -m1 ":TYPE:" "$$file" 2>/dev/null | cut -d: -f2-); \
		echo "$$file:[$$TYPE] $$TITLE" >> .index; \
	done

# Quick TODO overview
todo-summary:
	@echo "TODO Summary:"
	@echo "Total: $$(grep -c "^\*\+ TODO" .todos)"
	@echo "By Priority:"
	@grep "^\*\+ TODO.*:PRIORITY: A" .todos | wc -l | xargs echo "  High (A):"
	@grep "^\*\+ TODO.*:PRIORITY: B" .todos | wc -l | xargs echo "  Medium (B):"
	@grep "^\*\+ TODO.*:PRIORITY: C" .todos | wc -l | xargs echo "  Low (C):"

# Update todos
todos-rebuild:
	@echo "# TODOs - Generated $(shell date)" > .todos
	@grep -r "^\*\+ TODO" --include="*.org" . >> .todos || true

