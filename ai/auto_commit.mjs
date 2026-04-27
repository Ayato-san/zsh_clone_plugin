import { execFileSync } from 'node:child_process'
import { appendFileSync, existsSync, readFileSync, writeFileSync } from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const __filename = fileURLToPath(import.meta.url)
const __dirname = path.dirname(__filename)
const repoRoot = path.resolve(__dirname, '..', '..')
const messageFile = path.join(__dirname, 'commit_message.txt')
const logFile = path.join(__dirname, 'auto-commit.log')
const dryRun = process.argv.includes('--dry-run')

function log(message) {
  appendFileSync(logFile, `[${new Date().toISOString()}] ${message}\n`)
}

function runGit(args, options = {}) {
  return execFileSync('git', args, {
    cwd: repoRoot,
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
    ...options,
  })?.trim()
}

function tryRunGit(args) {
  try {
    return runGit(args)
  } catch (error) {
    log(`git ${args.join(' ')} failed: ${error.message}`)
    return ''
  }
}

function consumeCommitMessage() {
  if (!existsSync(messageFile)) {
    log('no temporary commit message found')
    return ''
  }

  const message = readFileSync(messageFile, 'utf8').trim()
  writeFileSync(messageFile, '')

  if (!message) {
    log('temporary commit message was empty')
  }

  return message
}

function classifyCommitType(files) {
  if (files.length === 0) {
    return 'chore'
  }

  if (files.every((file) => file.endsWith('.md') || file.startsWith('.github/instructions/'))) {
    return 'docs'
  }

  if (files.every((file) => /(^|\/)(tests?|__tests__|specs?)(\/|$)|\.(spec|test)\./.test(file))) {
    return 'test'
  }

  if (files.some((file) => file.startsWith('.github/workflows/'))) {
    return 'ci'
  }

  if (files.every((file) => /\.(css|scss|sass|less)$/.test(file))) {
    return 'style'
  }

  if (
    files.every((file) =>
      /(^|\/)(package\.json|yarn\.lock|pnpm-lock\.yaml|package-lock\.json|tsconfig.*\.json|vite\.config\.|eslint\.config\.)/.test(
        file
      )
    )
  ) {
    return 'build'
  }

  if (files.every((file) => file.startsWith('.github/'))) {
    return 'chore'
  }

  return 'feat'
}

function describeFiles(files) {
  const explicitDescription = process.env.AUTO_COMMIT_DESCRIPTION?.trim()

  if (explicitDescription) {
    return explicitDescription
  }

  if (files.length === 0) {
    return 'update workspace files'
  }

  if (files.length === 1) {
    const [file] = files
    return `update ${path.posix.basename(file).replace(/\.[^.]+$/, '')}`
  }

  const roots = [...new Set(files.map((file) => file.split('/')[0] || '.'))]

  if (roots.length === 1) {
    return `update ${roots[0]} files`
  }

  return `update ${files.length} files`
}

function buildCommitMessage(files) {
  const configuredType = process.env.AUTO_COMMIT_TYPE?.trim()
  const type = configuredType || classifyCommitType(files)
  return `${type}: ${describeFiles(files)}`
}

function stageAllChanges() {
  runGit(['add', '.'])
}

function getStagedFiles() {
  return tryRunGit(['diff', '--cached', '--name-only'])
    .split(/\r?\n/)
    .map((file) => file.trim())
    .filter(Boolean)
}

function hasPendingChanges() {
  return tryRunGit(['status', '--porcelain']) !== ''
}

function getConfiguredCoAuthor() {
  const name = tryRunGit(['config', '--get', 'user.name'])
  const email = tryRunGit(['config', '--get', 'user.email'])

  if (!name || !email) {
    return ''
  }

  return `Co-authored-by: ${name} <${email}>`
}

function commitChanges(message) {
  const coAuthor = getConfiguredCoAuthor()
  const args = ['commit', '--author=Github Copilot <copilot@github.com>', '-m', message]

  if (coAuthor) {
    args.push('-m', coAuthor)
  }

  runGit(args, {
    stdio: 'inherit',
  })
}

function main() {
  if (!hasPendingChanges()) {
    console.log('auto-commit: no changes to commit')
    return
  }

  log('auto-commit hook started')

  const explicitMessage = consumeCommitMessage()
  stageAllChanges()

  const stagedFiles = getStagedFiles()

  if (stagedFiles.length === 0) {
    log('no staged files after git add .')
    console.log('auto-commit: no staged changes after git add .')
    return
  }

  const commitMessage = explicitMessage || buildCommitMessage(stagedFiles)
  log(`using commit message: ${commitMessage}`)

  if (dryRun) {
    console.log(`auto-commit: ${commitMessage}`)
    return
  }

  commitChanges(commitMessage)
  log('commit completed successfully')
}

main()
