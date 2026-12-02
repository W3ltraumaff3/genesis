import { GOALS } from '@genesis/contracts';
import { NL_ACTIONS } from './nl.js';

/**
 * JSON schemas passed to Ollama structured outputs. They mirror the Zod
 * validators, which remain the authority after the response arrives.
 */
export const nlResponseJsonSchema: Record<string, unknown> = {
  type: 'object',
  additionalProperties: false,
  required: ['intents'],
  properties: {
    intents: {
      type: 'array',
      maxItems: 6,
      items: {
        type: 'object',
        additionalProperties: false,
        required: ['action', 'explanation', 'confidence'],
        properties: {
          action: { type: 'string', enum: [...NL_ACTIONS] },
          targetName: { type: 'string' },
          targetId: { type: 'string' },
          goal: { type: 'string', enum: [...GOALS] },
          amount: { type: 'integer', minimum: 1, maximum: 500 },
          durationMinutes: { type: 'integer', minimum: 1, maximum: 10080 },
          explanation: { type: 'string' },
          confidence: { type: 'number', minimum: 0, maximum: 1 }
        }
      }
    },
    message: { type: 'string' }
  }
};

export const strategyJsonSchema: Record<string, unknown> = {
  type: 'object',
  additionalProperties: false,
  required: ['goalId', 'durationDays', 'rationale'],
  properties: {
    goalId: { type: 'string', enum: [...GOALS] },
    durationDays: { type: 'integer', minimum: 1, maximum: 5 },
    rationale: { type: 'string' }
  }
};

export const oracleJsonSchema: Record<string, unknown> = {
  type: 'object',
  additionalProperties: false,
  required: ['suggestions'],
  properties: {
    suggestions: {
      type: 'array',
      minItems: 1,
      maxItems: 3,
      items: {
        type: 'object',
        additionalProperties: false,
        required: ['title', 'rationale', 'suggestedPrompt', 'risk'],
        properties: {
          title: { type: 'string' },
          rationale: { type: 'string' },
          suggestedPrompt: { type: 'string' },
          risk: { type: 'string', enum: ['low', 'medium', 'high'] }
        }
      }
    },
    message: { type: 'string' }
  }
};

export const chronicleJsonSchema: Record<string, unknown> = {
  type: 'object',
  additionalProperties: false,
  required: ['text'],
  properties: {
    text: { type: 'string' },
    evidenceIds: {
      type: 'array',
      items: { type: 'number' },
      maxItems: 16
    }
  }
};

export const innerVoiceJsonSchema: Record<string, unknown> = {
  type: 'object',
  additionalProperties: false,
  required: ['thought', 'tone'],
  properties: {
    thought: { type: 'string' },
    tone: {
      type: 'string',
      enum: ['curious', 'warm', 'afraid', 'resentful', 'hopeful', 'weary', 'amused']
    }
  }
};
