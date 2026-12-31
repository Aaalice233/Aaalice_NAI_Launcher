import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/permissions/permissions.dart';

void main() {
  test('production toolbox names receive semantic permission metadata', () {
    expect(
      describeAgentToolPermission('queue_image_task').domain,
      AgentPermissionDomain.generationQueue,
    );
    expect(
      describeAgentToolPermission('list_online_gallery_sources').operation,
      AgentPermissionOperation.read,
    );
    expect(
      describeAgentToolPermission('delete_tag_library_category').operation,
      AgentPermissionOperation.delete,
    );
    for (final toolName in [
      'set_character_layout_mode',
      'reorder_characters',
      'clear_characters',
    ]) {
      expect(
        describeAgentToolPermission(toolName).domain,
        AgentPermissionDomain.prompt,
      );
    }
    expect(
      describeAgentToolPermission('clear_characters').operation,
      AgentPermissionOperation.delete,
    );
    expect(
      describeAgentToolPermission('select_generated_image'),
      isA<AgentToolPermissionDescriptor>()
          .having(
            (value) => value.domain,
            'domain',
            AgentPermissionDomain.appNavigation,
          )
          .having(
            (value) => value.operation,
            'operation',
            AgentPermissionOperation.execute,
          ),
    );
    expect(
      describeAgentToolPermission('open_generation_image_workflow'),
      isA<AgentToolPermissionDescriptor>()
          .having(
            (value) => value.domain,
            'domain',
            AgentPermissionDomain.generation,
          )
          .having(
            (value) => value.operation,
            'operation',
            AgentPermissionOperation.execute,
          )
          .having((value) => value.mayConsumeAnlas, 'mayConsumeAnlas', isFalse),
    );
    expect(
      describeAgentToolPermission('set_generated_image_favorite').domain,
      AgentPermissionDomain.localGallery,
    );
    expect(
      describeAgentToolPermission('save_generated_image'),
      isA<AgentToolPermissionDescriptor>()
          .having((value) => value.domain, 'domain', AgentPermissionDomain.file)
          .having(
            (value) => value.operation,
            'operation',
            AgentPermissionOperation.create,
          ),
    );
    for (final toolName in const [
      'copy_generated_image_to_clipboard',
      'send_generated_image_to_krita',
      'cloud_sync_push',
    ]) {
      expect(
        describeAgentToolPermission(toolName),
        isA<AgentToolPermissionDescriptor>()
            .having(
              (value) => value.domain,
              'domain',
              AgentPermissionDomain.externalActions,
            )
            .having(
              (value) => value.operation,
              'operation',
              AgentPermissionOperation.execute,
            )
            .having(
              (value) => value.mayConsumeAnlas,
              'mayConsumeAnlas',
              isFalse,
            )
            .having(
              (value) => value.deletesStoredData,
              'deletesStoredData',
              isFalse,
            ),
      );
    }
  });

  group('stored-data deletions', () {
    const storedDataDeletions = [
      'delete_fixed_tag',
      'delete_tag_library_entry',
      'delete_tag_library_category',
      'delete_precise_reference_entry',
      'delete_vibe_library_entry',
      'delete_generation_queue_task',
      'clear_failed_generation_queue_tasks',
    ];
    const pageStateRemovals = [
      'remove_character',
      'clear_characters',
      'remove_active_vibe',
      'remove_active_precise_reference',
      'clear_generation_source_image',
      'cancel_generation_preparation',
      'cancel_manual_inpaint_draft',
      'clear_completed_generation_queue_tasks',
    ];

    test('are told apart from page-state removals', () {
      for (final name in storedDataDeletions) {
        final descriptor = describeAgentToolPermission(name);
        expect(descriptor.deletesStoredData, isTrue, reason: name);
        expect(
          descriptor.operation,
          AgentPermissionOperation.delete,
          reason: name,
        );
      }
      for (final name in pageStateRemovals) {
        final descriptor = describeAgentToolPermission(name);
        expect(descriptor.deletesStoredData, isFalse, reason: name);
        expect(
          descriptor.operation,
          AgentPermissionOperation.delete,
          reason: name,
        );
      }
      expect(
        describeAgentToolPermission('delete_vibe_library_folder'),
        isA<AgentToolPermissionDescriptor>().having(
          (value) => value.deletesStoredData,
          'deletesStoredData',
          isTrue,
        ),
        reason: 'new delete_ tools must default to confirmation',
      );
      expect(
        describeAgentToolPermission('update_fixed_tag').deletesStoredData,
        isFalse,
      );
    });

    test('still ask in full access while page-state removals run', () {
      const toolNames = [...storedDataDeletions, ...pageStateRemovals];
      final catalog = AgentToolPermissionCatalog(
        toolNames: toolNames,
        descriptors: [
          for (final name in toolNames) describeAgentToolPermission(name),
        ],
      );

      for (final mode in const {
        AgentAccessMode.readOnly,
        AgentAccessMode.askBeforeWrite,
        AgentAccessMode.allowWrite,
      }) {
        final policy = AgentPermissionPolicy({
          for (final domain in AgentPermissionDomain.values) domain: mode,
        });
        for (final name in toolNames) {
          final expected = switch (mode) {
            AgentAccessMode.readOnly ||
            AgentAccessMode.blocked => AgentPermissionDecision.block,
            AgentAccessMode.askBeforeWrite => AgentPermissionDecision.ask,
            AgentAccessMode.allowWrite =>
              storedDataDeletions.contains(name)
                  ? AgentPermissionDecision.ask
                  : AgentPermissionDecision.allow,
          };
          expect(
            catalog.decide(toolName: name, policy: policy),
            expected,
            reason: '${mode.name}/$name',
          );
        }
      }
    });
  });

  test('image mutations follow safe, ask, and full-access policies', () {
    const toolNames = [
      'select_generated_image',
      'open_generation_image_workflow',
      'set_generated_image_favorite',
      'save_generated_image',
      'copy_generated_image_to_clipboard',
      'send_generated_image_to_krita',
      'cloud_sync_push',
    ];
    final descriptors = [
      for (final name in toolNames) describeAgentToolPermission(name),
    ];
    final catalog = AgentToolPermissionCatalog(
      toolNames: toolNames,
      descriptors: descriptors,
    );

    for (final mode in const {
      AgentAccessMode.readOnly,
      AgentAccessMode.askBeforeWrite,
      AgentAccessMode.allowWrite,
    }) {
      final policy = AgentPermissionPolicy({
        for (final domain in AgentPermissionDomain.values) domain: mode,
      });
      final expected = switch (mode) {
        AgentAccessMode.readOnly => AgentPermissionDecision.block,
        AgentAccessMode.askBeforeWrite => AgentPermissionDecision.ask,
        AgentAccessMode.allowWrite => AgentPermissionDecision.allow,
        AgentAccessMode.blocked => AgentPermissionDecision.block,
      };
      for (final name in toolNames) {
        expect(
          catalog.decide(toolName: name, policy: policy),
          expected,
          reason: '$mode/$name',
        );
      }
    }
  });

  group('AgentPermissionPolicy', () {
    test('defaults omitted domains to blocked', () {
      final policy = AgentPermissionPolicy(const {});

      expect(
        policy.decide(
          AgentPermissionDomain.onlineGallery,
          AgentPermissionOperation.read,
        ),
        AgentPermissionDecision.block,
      );
    });

    test('applies access modes to ordinary operations', () {
      final policy = AgentPermissionPolicy(const {
        AgentPermissionDomain.status: AgentAccessMode.readOnly,
        AgentPermissionDomain.prompt: AgentAccessMode.askBeforeWrite,
        AgentPermissionDomain.settings: AgentAccessMode.allowWrite,
      });

      expect(
        policy.decide(
          AgentPermissionDomain.status,
          AgentPermissionOperation.read,
        ),
        AgentPermissionDecision.allow,
      );
      expect(
        policy.decide(
          AgentPermissionDomain.status,
          AgentPermissionOperation.update,
        ),
        AgentPermissionDecision.block,
      );
      expect(
        policy.decide(
          AgentPermissionDomain.prompt,
          AgentPermissionOperation.create,
        ),
        AgentPermissionDecision.ask,
      );
      expect(
        policy.decide(
          AgentPermissionDomain.settings,
          AgentPermissionOperation.execute,
        ),
        AgentPermissionDecision.allow,
      );
    });

    test('destructive operations follow the domain mode like other writes', () {
      const expected = {
        AgentAccessMode.readOnly: AgentPermissionDecision.block,
        AgentAccessMode.askBeforeWrite: AgentPermissionDecision.ask,
        AgentAccessMode.allowWrite: AgentPermissionDecision.allow,
      };
      for (final entry in expected.entries) {
        final policy = AgentPermissionPolicy({
          AgentPermissionDomain.generationQueue: entry.key,
        });
        for (final operation in const {
          AgentPermissionOperation.delete,
          AgentPermissionOperation.overwrite,
          AgentPermissionOperation.move,
        }) {
          expect(
            policy.decide(AgentPermissionDomain.generationQueue, operation),
            entry.value,
            reason: '${entry.key.name}/${operation.name}',
          );
        }
      }
    });
  });

  group('AgentToolPermissionCatalog', () {
    const read = AgentToolPermissionDescriptor(
      toolName: 'read_status',
      domain: AgentPermissionDomain.status,
      operation: AgentPermissionOperation.read,
    );
    const generate = AgentToolPermissionDescriptor(
      toolName: 'generate',
      domain: AgentPermissionDomain.generation,
      operation: AgentPermissionOperation.execute,
      mayConsumeAnlas: true,
    );

    test('looks up and evaluates registered tool names', () {
      final catalog = AgentToolPermissionCatalog(
        toolNames: const ['read_status', 'generate'],
        descriptors: const [read, generate],
      );

      expect(catalog.descriptorFor('read_status'), same(read));
      final policy = AgentPermissionPolicy(const {
        AgentPermissionDomain.generation: AgentAccessMode.allowWrite,
      });
      expect(
        catalog.decide(toolName: 'generate', policy: policy),
        AgentPermissionDecision.confirmCharge,
      );
      expect(
        catalog.decide(toolName: 'generate', policy: policy, estimatedAnlas: 0),
        AgentPermissionDecision.allow,
      );
      expect(
        catalog.decide(
          toolName: 'generate',
          policy: policy,
          estimatedAnlas: -3,
        ),
        AgentPermissionDecision.block,
      );
      expect(() => catalog.descriptorFor('unknown'), throwsStateError);
    });

    test('applies the permission mode by operation before billing', () {
      const mutation = AgentToolPermissionDescriptor(
        toolName: 'mutate',
        domain: AgentPermissionDomain.prompt,
        operation: AgentPermissionOperation.update,
      );
      const deletion = AgentToolPermissionDescriptor(
        toolName: 'delete',
        domain: AgentPermissionDomain.prompt,
        operation: AgentPermissionOperation.delete,
      );
      final catalog = AgentToolPermissionCatalog(
        toolNames: const ['read_status', 'mutate', 'delete', 'generate'],
        descriptors: const [read, mutation, deletion, generate],
      );

      AgentPermissionPolicy policy(AgentAccessMode mode) =>
          AgentPermissionPolicy({
            AgentPermissionDomain.status: mode,
            AgentPermissionDomain.prompt: mode,
            AgentPermissionDomain.generation: mode,
          });

      final expected = {
        AgentAccessMode.readOnly: const [
          AgentPermissionDecision.allow,
          AgentPermissionDecision.block,
          AgentPermissionDecision.block,
          AgentPermissionDecision.block,
          AgentPermissionDecision.block,
        ],
        AgentAccessMode.askBeforeWrite: const [
          AgentPermissionDecision.allow,
          AgentPermissionDecision.ask,
          AgentPermissionDecision.ask,
          AgentPermissionDecision.ask,
          AgentPermissionDecision.confirmCharge,
        ],
        AgentAccessMode.allowWrite: const [
          AgentPermissionDecision.allow,
          AgentPermissionDecision.allow,
          AgentPermissionDecision.allow,
          AgentPermissionDecision.allow,
          AgentPermissionDecision.confirmCharge,
        ],
      };
      for (final entry in expected.entries) {
        final current = policy(entry.key);
        expect(
          [
            catalog.decide(toolName: 'read_status', policy: current),
            catalog.decide(toolName: 'mutate', policy: current),
            catalog.decide(toolName: 'delete', policy: current),
            catalog.decide(
              toolName: 'generate',
              policy: current,
              estimatedAnlas: 0,
            ),
            catalog.decide(
              toolName: 'generate',
              policy: current,
              estimatedAnlas: 3,
            ),
          ],
          entry.value,
          reason: entry.key.name,
        );
      }
    });

    test('confirmAtThreshold only waives known charges below it', () {
      final catalog = AgentToolPermissionCatalog(
        toolNames: const ['generate'],
        descriptors: const [generate],
      );
      AgentPermissionDecision decide(
        int? estimate,
        int? threshold, {
        AgentAccessMode mode = AgentAccessMode.allowWrite,
      }) => catalog.decide(
        toolName: 'generate',
        policy: AgentPermissionPolicy({
          AgentPermissionDomain.generation: mode,
        }, chargeApproval: AgentChargeApproval.confirmAtThreshold),
        estimatedAnlas: estimate,
        chargeConfirmThreshold: threshold,
      );

      expect(decide(49, 50), AgentPermissionDecision.allow);
      expect(decide(50, 50), AgentPermissionDecision.confirmCharge);
      expect(decide(5000, null), AgentPermissionDecision.allow);
      expect(decide(null, null), AgentPermissionDecision.confirmCharge);
      expect(decide(null, 50), AgentPermissionDecision.confirmCharge);
      expect(decide(0, 50), AgentPermissionDecision.allow);
      expect(decide(-1, null), AgentPermissionDecision.block);
      expect(
        decide(10, null, mode: AgentAccessMode.askBeforeWrite),
        AgentPermissionDecision.ask,
        reason: 'waiving the charge must not waive the write approval',
      );
      expect(
        decide(10, null, mode: AgentAccessMode.readOnly),
        AgentPermissionDecision.block,
      );
    });

    test('confirmEach ignores the threshold', () {
      final catalog = AgentToolPermissionCatalog(
        toolNames: const ['generate'],
        descriptors: const [generate],
      );
      expect(
        catalog.decide(
          toolName: 'generate',
          policy: AgentPermissionPolicy(const {
            AgentPermissionDomain.generation: AgentAccessMode.allowWrite,
          }),
          estimatedAnlas: 1,
          chargeConfirmThreshold: 50,
        ),
        AgentPermissionDecision.confirmCharge,
      );
    });

    test('agentPermissionPolicy pairs threshold charges with full access', () {
      expect(
        agentPermissionPolicy(
          safeMode: false,
          fullAccess: true,
          chargeApproval: AgentChargeApproval.confirmAtThreshold,
        ).chargeApproval,
        AgentChargeApproval.confirmAtThreshold,
      );
      expect(
        agentPermissionPolicy(safeMode: false, fullAccess: true).chargeApproval,
        AgentChargeApproval.confirmEach,
      );
      expect(
        () => agentPermissionPolicy(
          safeMode: false,
          fullAccess: false,
          chargeApproval: AgentChargeApproval.confirmAtThreshold,
        ),
        throwsA(isA<AssertionError>()),
      );
    });

    test('rejects missing, duplicate, and unknown descriptors', () {
      expect(
        () => AgentToolPermissionCatalog(
          toolNames: const ['read_status', 'generate'],
          descriptors: const [read],
        ),
        throwsArgumentError,
      );
      expect(
        () => AgentToolPermissionCatalog(
          toolNames: const ['read_status'],
          descriptors: const [read, read],
        ),
        throwsArgumentError,
      );
      expect(
        () => AgentToolPermissionCatalog(
          toolNames: const ['generate'],
          descriptors: const [read],
        ),
        throwsArgumentError,
      );
    });
  });
}
