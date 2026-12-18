# lutaml/lutaml#1668 applied to the pinned lutaml, for the "after" render only.
require "lutaml/model"
require "lutaml/xml"
require "lutaml/xml/leptris/plan_serializer"

module WalkPlanTreeOnce
  def collect(tree)
    @walked ||= {}.compare_by_identity
    return if @walked.key?(tree)

    @walked[tree] = true
    super
  end
end
Lutaml::Xml::Leptris::PlanSerializer.singleton_class.const_get(:Namespaces).prepend(WalkPlanTreeOnce)
