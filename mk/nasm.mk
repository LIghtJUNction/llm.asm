# NASM records the includes and binary assets it actually reads.
define assemble
$(NASM) $(1) -MD $@.d.tmp -MP -MQ "$@" $< -o $@
mv -f $@.d.tmp $@.d
endef

# Force an existing stamp only after its recorded inputs change. This also
# lets make's dry-run and question modes report an up-to-date build accurately.
quote-config = '$(subst ','"'"',$(1))'
config-prerequisite = $(shell if test -f "$(1)" && ! printf '%s\n' $(call quote-config,$(2)) | cmp -s - "$(1)"; then printf FORCE; fi)

define update-config
@printf '%s\n' $(call quote-config,$(1)) > $@.tmp
@mv -f $@.tmp $@
endef

.PHONY: FORCE
FORCE:
